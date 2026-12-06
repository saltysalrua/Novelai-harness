#!/usr/bin/env python3
"""
构建 NovelAI Harness 本地 Danbooru 量化向量底包 (NHVEC1: .nhvec / .nhvec.gz)

用法示例：
1. 本地 GPU / Colab 用 sentence-transformers 构 BAAI/bge-m3 Int4 底包 (~21 MB gz，推荐):
   python tool/build_danbooru_vector_index.py \
     --input assets/danbooru.tsv.gz \
     --output danbooru_bge_m3_int4.nhvec.gz \
     --backend local --model BAAI/bge-m3 --quant int4 --max-tags 50000

2. 构极致轻量 1-bit Binary 底包 (~6.5 MB gz，配合免费 bge-reranker-v2-m3 手机极爽):
   python tool/build_danbooru_vector_index.py \
     --input assets/danbooru.tsv.gz \
     --output danbooru_bge_m3_bin.nhvec.gz \
     --backend local --model BAAI/bge-m3 --quant binary --max-tags 50000

3. 通过硅基流动免费 API / Ollama 构建（支持断点续传 --cache-dir）:
   python tool/build_danbooru_vector_index.py \
     --input assets/danbooru.tsv.gz \
     --output danbooru_bge_m3_int4.nhvec.gz \
     --backend openai \
     --base-url https://api.siliconflow.cn/v1 \
     --api-key $SILICONFLOW_API_KEY \
     --model BAAI/bge-m3 --quant int4 --max-tags 50000

4. 通过 Google Gemini 免费 API 构建 768 维底包:
   python tool/build_danbooru_vector_index.py \
     --input assets/danbooru.tsv.gz \
     --output danbooru_gemini_768_int4.nhvec.gz \
     --backend gemini \
     --api-key $GEMINI_API_KEY \
     --model gemini-embedding-001 --dim 768 --quant int4 --max-tags 50000
"""

from __future__ import annotations

import argparse
import gzip
import json
import math
import os
import struct
import sys
import time
import urllib.error
import urllib.request
from datetime import datetime, timezone
from pathlib import Path
from typing import Iterable, List, Sequence, Tuple

MAGIC = b"NHVEC1"
QUANT_CODES = {"int8": 0, "int4": 1, "binary": 2}
CAT_LABELS = {0: "General", 1: "Artist", 3: "Copyright", 4: "Character", 5: "Meta"}


def load_tags(
    tsv_path: Path,
    *,
    include_categories: Sequence[int],
    min_count: int,
    max_tags: int,
) -> List[Tuple[str, int, int, str, str]]:
    """读取 danbooru.tsv(.gz)，返回 (tag, count, category, zh, aliases) 列表（按热度降序）。"""
    opener = gzip.open if tsv_path.suffix == ".gz" else open
    allowed = set(include_categories)
    rows: List[Tuple[str, int, int, str, str]] = []
    with opener(tsv_path, "rt", encoding="utf-8") as f:
        for line in f:
            line = line.rstrip("\r\n")
            if not line:
                continue
            parts = line.split("\t")
            if len(parts) < 2:
                continue
            tag = parts[0].strip()
            if not tag:
                continue
            try:
                count = int(parts[1])
            except ValueError:
                continue
            if count < min_count:
                continue
            zh = parts[2].strip() if len(parts) > 2 else ""
            aliases = parts[3].strip() if len(parts) > 3 else ""
            cat = int(parts[4]) if len(parts) > 4 and parts[4].strip().isdigit() else 0
            if cat not in allowed:
                continue
            rows.append((tag, count, cat, zh, aliases))
    rows.sort(key=lambda r: r[1], reverse=True)
    if max_tags > 0:
        rows = rows[:max_tags]
    return rows


def build_semantic_text(tag: str, cat: int, zh: str, aliases: str) -> str:
    """将单条标签拼为跨语言语义文本，最大化中英文模糊匹配召回率。"""
    spaced = tag.replace("_", " ")
    cat_name = CAT_LABELS.get(cat, "General")
    parts = [spaced]
    if zh:
        parts.append(zh)
    if aliases:
        alias_list = [a.strip().replace("_", " ") for a in aliases.split(",") if a.strip()][:5]
        if alias_list:
            parts.append(", ".join(alias_list))
    parts.append(f"[{cat_name}]")
    return " | ".join(parts)


def l2_normalize(vec: Sequence[float]) -> List[float]:
    norm_sq = sum(v * v for v in vec)
    if norm_sq <= 1e-12:
        return [0.0] * len(vec)
    inv = 1.0 / math.sqrt(norm_sq)
    return [v * inv for v in vec]


def quantize_int8(vec: Sequence[float]) -> Tuple[float, bytes]:
    max_abs = max((abs(v) for v in vec), default=0.0)
    if max_abs <= 1e-12:
        return 0.0, bytes(len(vec))
    scale = max_abs / 127.0
    inv = 127.0 / max_abs
    arr = bytearray(len(vec))
    for i, v in enumerate(vec):
        q = max(-127, min(127, int(round(v * inv))))
        arr[i] = q & 0xFF
    return scale, bytes(arr)


def quantize_int4(vec: Sequence[float]) -> Tuple[float, bytes]:
    n = len(vec)
    max_abs = max((abs(v) for v in vec), default=0.0)
    out = bytearray((n + 1) >> 1)
    if max_abs <= 1e-12:
        for i in range(len(out)):
            out[i] = 0x88
        return 0.0, bytes(out)
    scale = max_abs / 7.0
    inv = 7.0 / max_abs
    for i in range(0, n, 2):
        q0 = max(-7, min(7, int(round(vec[i] * inv)))) + 8
        q1 = max(-7, min(7, int(round(vec[i + 1] * inv)))) + 8 if i + 1 < n else 8
        out[i >> 1] = (q0 & 0x0F) | ((q1 & 0x0F) << 4)
    return scale, bytes(out)


def quantize_binary(vec: Sequence[float]) -> bytes:
    n = len(vec)
    out = bytearray((n + 7) >> 3)
    for i, v in enumerate(vec):
        if v > 0.0:
            out[i >> 3] |= 1 << (i & 7)
    return bytes(out)


def _post_json(url: str, headers: dict, payload: dict, retries: int = 6) -> dict:
    data = json.dumps(payload, ensure_ascii=False).encode("utf-8")
    for attempt in range(retries):
        req = urllib.request.Request(url, data=data, headers=headers, method="POST")
        try:
            with urllib.request.urlopen(req, timeout=60) as resp:
                return json.loads(resp.read().decode("utf-8"))
        except urllib.error.HTTPError as e:
            body = e.read().decode("utf-8", errors="ignore")
            if e.code in (429, 500, 502, 503, 504) and attempt + 1 < retries:
                wait = min(30.0, 2.0 * (2**attempt))
                print(f"  [HTTP {e.code}] 等待 {wait:.1f}s 重试... ({body[:100]})", file=sys.stderr)
                time.sleep(wait)
                continue
            raise RuntimeError(f"HTTP {e.code}: {body[:300]}") from e
        except Exception as e:
            if attempt + 1 < retries:
                wait = min(20.0, 1.5 * (2**attempt))
                print(f"  [网络异常] 等待 {wait:.1f}s 重试: {e}", file=sys.stderr)
                time.sleep(wait)
                continue
            raise
    raise RuntimeError("超出最大重试次数")


def embed_openai_batch(
    texts: Sequence[str], *, base_url: str, api_key: str, model: str, dim: int
) -> List[List[float]]:
    url = base_url.rstrip("/")
    if not url.endswith("/embeddings"):
        url += "/embeddings"
    headers = {"Content-Type": "application/json"}
    if api_key:
        headers["Authorization"] = f"Bearer {api_key}"
    payload = {"model": model, "input": list(texts), "encoding_format": "float"}
    if dim > 0:
        payload["dimensions"] = dim
    resp = _post_json(url, headers, payload)
    items = sorted(resp["data"], key=lambda x: x.get("index", 0))
    return [l2_normalize(item["embedding"]) for item in items]


def embed_gemini_batch(
    texts: Sequence[str], *, base_url: str, api_key: str, model: str, dim: int
) -> List[List[float]]:
    model_path = model if model.startswith("models/") else f"models/{model}"
    url = f"{base_url.rstrip('/')}/{model_path}:batchEmbedContents"
    headers = {"Content-Type": "application/json", "x-goog-api-key": api_key}
    reqs = []
    for t in texts:
        item = {
            "model": model_path,
            "content": {"parts": [{"text": t}]},
            "taskType": "RETRIEVAL_DOCUMENT",
        }
        if dim > 0:
            item["outputDimensionality"] = dim
        reqs.append(item)
    resp = _post_json(url, headers, {"requests": reqs})
    return [l2_normalize(e["values"]) for e in resp["embeddings"]]


def embed_local_transformers(
    texts: Sequence[str], *, model: str, batch_size: int
) -> List[List[float]]:
    """使用原生 transformers + torch (FP16 CUDA + 长度分桶) 计算 BGE-M3 CLS 向量。"""
    import torch  # type: ignore
    import torch.nn.functional as F  # type: ignore
    from transformers import AutoModel, AutoTokenizer  # type: ignore

    device = "cuda" if torch.cuda.is_available() else "cpu"
    dtype = torch.float16 if device == "cuda" else torch.float32
    print(f"加载本地模型 {model} (device={device}, dtype={dtype}) ...")
    tokenizer = AutoTokenizer.from_pretrained(model)
    net = AutoModel.from_pretrained(model, dtype=dtype)
    net.to(device)
    net.eval()

    # 按字符长度排序分桶，减少 batch 内 padding 浪费，算完还原原顺序
    order = sorted(range(len(texts)), key=lambda i: len(texts[i]))
    results: List[List[float] | None] = [None] * len(texts)
    t0 = time.time()
    done = 0
    with torch.inference_mode():
        for start in range(0, len(order), batch_size):
            idx_batch = order[start : start + batch_size]
            batch_texts = [texts[i] for i in idx_batch]
            enc = tokenizer(
                batch_texts,
                padding=True,
                truncation=True,
                max_length=256,
                return_tensors="pt",
            ).to(device)
            out = net(**enc)
            cls_emb = out.last_hidden_state[:, 0].float()
            cls_emb = F.normalize(cls_emb, p=2, dim=1)
            rows_cpu = cls_emb.cpu().numpy()
            for k, orig_idx in enumerate(idx_batch):
                results[orig_idx] = rows_cpu[k].tolist()
            done += len(idx_batch)
            if done % (batch_size * 20) == 0 or done == len(order):
                elapsed = time.time() - t0
                rate = done / max(elapsed, 1e-3)
                print(
                    f"推理进度: {done} / {len(order)} "
                    f"({done * 100.0 / len(order):.1f}%) | {rate:.0f} 条/秒",
                    flush=True,
                )
    return [r for r in results if r is not None]


def embed_local_sentence_transformers(
    texts: Sequence[str], *, model: str, batch_size: int
) -> List[List[float]]:
    try:
        import transformers  # type: ignore  # noqa: F401
        import torch  # type: ignore  # noqa: F401
    except ImportError:
        pass
    else:
        return embed_local_transformers(texts, model=model, batch_size=batch_size)

    try:
        from sentence_transformers import SentenceTransformer  # type: ignore
    except ImportError as e:
        raise RuntimeError(
            "使用 --backend local 需要安装 transformers + torch 或 sentence-transformers"
        ) from e
    print(f"加载本地模型 {model} ...")
    st = SentenceTransformer(model)
    embs = st.encode(
        list(texts),
        batch_size=batch_size,
        normalize_embeddings=True,
        show_progress_bar=True,
    )
    return [row.tolist() for row in embs]


def compute_vectors(
    texts: Sequence[str], args: argparse.Namespace
) -> List[List[float]]:
    if args.backend == "local":
        return embed_local_sentence_transformers(
            texts, model=args.model, batch_size=args.batch_size
        )

    cache_file = Path(args.cache_file) if args.cache_file else None
    cached: List[List[float]] = []
    if cache_file and cache_file.exists():
        with open(cache_file, "rt", encoding="utf-8") as f:
            for line in f:
                if line.strip():
                    cached.append(json.loads(line))
        print(f"从断点缓存恢复 {len(cached)} / {len(texts)} 条向量")

    out_mode = "at" if cached else "wt"
    cache_fp = open(cache_file, out_mode, encoding="utf-8") if cache_file else None
    try:
        vectors = list(cached)
        start = len(vectors)
        bs = args.batch_size
        while start < len(texts):
            batch = texts[start : start + bs]
            if args.backend == "openai":
                vecs = embed_openai_batch(
                    batch,
                    base_url=args.base_url,
                    api_key=args.api_key,
                    model=args.model,
                    dim=args.dim,
                )
            elif args.backend == "gemini":
                vecs = embed_gemini_batch(
                    batch,
                    base_url=args.base_url,
                    api_key=args.api_key,
                    model=args.model,
                    dim=args.dim,
                )
            else:
                raise ValueError(f"未知后端: {args.backend}")
            vectors.extend(vecs)
            if cache_fp:
                for v in vecs:
                    cache_fp.write(json.dumps(v) + "\n")
                cache_fp.flush()
            start += len(batch)
            print(f"进度: {start} / {len(texts)} ({start * 100.0 / len(texts):.1f}%)")
            if args.sleep > 0:
                time.sleep(args.sleep)
        return vectors
    finally:
        if cache_fp:
            cache_fp.close()


def write_nhvec(
    output_path: Path,
    *,
    rows: Sequence[Tuple[str, int, int, str, str]],
    vectors: Sequence[Sequence[float]],
    quant: str,
    model: str,
    provider: str,
) -> None:
    count = len(rows)
    if count == 0 or count != len(vectors):
        raise ValueError("词条与向量数量不匹配或为空")
    dim = len(vectors[0])
    quant_code = QUANT_CODES[quant]

    meta_bytes = json.dumps(
        {
            "model": model,
            "provider": provider,
            "createdAt": datetime.now(timezone.utc).isoformat(),
        },
        ensure_ascii=False,
    ).encode("utf-8")

    tsv_lines = []
    for tag, cnt, cat, zh, _ in rows:
        clean_tag = tag.replace("\t", " ").replace("\n", " ").strip()
        clean_zh = zh.replace("\t", " ").replace("\n", " ").strip()
        tsv_lines.append(f"{clean_tag}\t{cnt}\t{cat}\t{clean_zh}\n")
    tag_table_bytes = "".join(tsv_lines).encode("utf-8")

    scales_buf = bytearray()
    vecs_buf = bytearray()
    try:
        import numpy as np  # type: ignore

        mat = np.asarray(vectors, dtype=np.float32)
        norms = np.linalg.norm(mat, axis=1, keepdims=True)
        norms = np.where(norms > 1e-12, norms, 1.0)
        mat = mat / norms
        if quant == "int8":
            max_abs = np.max(np.abs(mat), axis=1)
            scales = np.where(max_abs > 1e-12, max_abs / 127.0, 0.0).astype("<f4")
            inv = np.where(max_abs > 1e-12, 127.0 / max_abs, 0.0)[:, None]
            q = np.clip(np.rint(mat * inv), -127, 127).astype(np.int8)
            scales_buf.extend(scales.tobytes())
            vecs_buf.extend(q.tobytes())
        elif quant == "int4":
            max_abs = np.max(np.abs(mat), axis=1)
            scales = np.where(max_abs > 1e-12, max_abs / 7.0, 0.0).astype("<f4")
            inv = np.where(max_abs > 1e-12, 7.0 / max_abs, 0.0)[:, None]
            q = (np.clip(np.rint(mat * inv), -7, 7).astype(np.int16) + 8).astype(np.uint8)
            if dim % 2 == 1:
                q = np.pad(q, ((0, 0), (0, 1)), constant_values=8)
            packed = (q[:, 0::2] & 0x0F) | ((q[:, 1::2] & 0x0F) << 4)
            scales_buf.extend(scales.tobytes())
            vecs_buf.extend(packed.tobytes())
        elif quant == "binary":
            bits = (mat > 0.0).astype(np.uint8)
            packed = np.packbits(bits, axis=1, bitorder="little")
            vecs_buf.extend(packed.tobytes())
    except ImportError:
        for vec in vectors:
            norm = l2_normalize(vec)
            if quant == "int8":
                scale, data = quantize_int8(norm)
                scales_buf.extend(struct.pack("<f", scale))
                vecs_buf.extend(data)
            elif quant == "int4":
                scale, data = quantize_int4(norm)
                scales_buf.extend(struct.pack("<f", scale))
                vecs_buf.extend(data)
            elif quant == "binary":
                vecs_buf.extend(quantize_binary(norm))

    header = MAGIC + struct.pack("<BBIII", quant_code, 0, count, dim, len(meta_bytes))
    raw = (
        header
        + meta_bytes
        + struct.pack("<I", len(tag_table_bytes))
        + tag_table_bytes
        + bytes(scales_buf)
        + bytes(vecs_buf)
    )

    output_path.parent.mkdir(parents=True, exist_ok=True)
    if output_path.suffix == ".gz":
        with gzip.open(output_path, "wb", compresslevel=6) as f:
            f.write(raw)
    else:
        output_path.write_bytes(raw)

    disk_mb = output_path.stat().st_size / (1024 * 1024)
    raw_mb = len(raw) / (1024 * 1024)
    print(
        f"导出完成: {output_path} | {count} 词 × {dim} 维 | {quant.upper()} "
        f"| 磁盘 {disk_mb:.2f} MB (解压后 {raw_mb:.2f} MB)"
    )


def main(argv: Sequence[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="构建 NHVEC1 Danbooru 量化向量底包")
    parser.add_argument("--input", default="assets/danbooru.tsv.gz", help="输入词库 TSV 或 .tsv.gz")
    parser.add_argument("--output", default="danbooru_bge_m3_int4.nhvec.gz", help="输出 .nhvec 或 .nhvec.gz")
    parser.add_argument("--backend", choices=["local", "openai", "gemini"], default="local")
    parser.add_argument("--base-url", default="", help="API 基址 (openai 默认硅基流动, gemini 默认官方)")
    parser.add_argument("--api-key", default="", help="API Key (也可通过环境变量提供)")
    parser.add_argument("--model", default="BAAI/bge-m3", help="Embedding 模型名或本地目录")
    parser.add_argument("--model-name", default="", help="写入底包元数据的规范模型名（本地路径推理时可指定如 BAAI/bge-m3）")
    parser.add_argument("--dim", type=int, default=0, help="可选输出维度 (Gemini 推荐 768)")
    parser.add_argument(
        "--quant",
        default="int4",
        help="量化格式，支持 int8/int4/binary 或逗号分隔同时导出多种（如 int4,binary）",
    )
    parser.add_argument("--categories", default="0,3,4,5", help="收录的分类 ID (默认跳过 1=Artist)")
    parser.add_argument("--min-count", type=int, default=50, help="最低热度阈值")
    parser.add_argument("--max-tags", type=int, default=50000, help="最大收录词条数 (0=不限制，按热度降序)")
    parser.add_argument(
        "--tiers",
        default="",
        help="可选：单次推理后按多档位切片导出，逗号分隔（如 50k:50000,80k:80424,full:0）",
    )
    parser.add_argument("--batch-size", type=int, default=32, help="每批向量化条数")
    parser.add_argument("--sleep", type=float, default=0.0, help="批次间休眠秒数 (防免费 API 限流)")
    parser.add_argument("--cache-file", default="", help="断点续传 JSONL 缓存路径")
    parser.add_argument("--self-test", action="store_true", help="离线用确定性模拟向量快速自检输出格式")
    args = parser.parse_args(argv)

    if not args.base_url:
        args.base_url = (
            "https://generativelanguage.googleapis.com/v1beta"
            if args.backend == "gemini"
            else "https://api.siliconflow.cn/v1"
        )
    if not args.api_key:
        args.api_key = (
            os.environ.get("GEMINI_API_KEY", "")
            if args.backend == "gemini"
            else os.environ.get("SILICONFLOW_API_KEY", os.environ.get("OPENAI_API_KEY", ""))
        )

    cats = [int(c.strip()) for c in args.categories.split(",") if c.strip().isdigit()]
    tier_specs: List[Tuple[str, int]] = []
    if args.tiers.strip():
        for raw_spec in args.tiers.split(","):
            raw_spec = raw_spec.strip()
            if not raw_spec:
                continue
            if ":" in raw_spec:
                label, lim_s = raw_spec.split(":", 1)
                tier_specs.append((label.strip(), int(lim_s.strip())))
            else:
                lim = int(raw_spec)
                tier_specs.append(("full" if lim <= 0 else f"{lim // 1000}k", lim))
        need_max = 0 if any(lim <= 0 for _, lim in tier_specs) else max(lim for _, lim in tier_specs)
    else:
        need_max = args.max_tags

    rows = load_tags(
        Path(args.input),
        include_categories=cats,
        min_count=args.min_count,
        max_tags=32 if args.self_test else need_max,
    )
    print(f"已筛选 {len(rows)} 条 Danbooru 词条 (分类={cats}, min_count>={args.min_count})")

    if args.self_test:
        dim = args.dim if args.dim > 0 else 16
        vectors = [[math.sin(i * 0.3 + j * 0.7) for j in range(dim)] for i in range(len(rows))]
    else:
        texts = [build_semantic_text(t, c, zh, al) for t, _, c, zh, al in rows]
        vectors = compute_vectors(texts, args)

    provider = "gemini" if args.backend == "gemini" else "openai_compatible"
    model_name = args.model_name.strip() or args.model
    quants = [q.strip().lower() for q in args.quant.split(",") if q.strip()]
    for q in quants:
        if q not in QUANT_CODES:
            raise ValueError(f"不支持的量化格式: {q}")
    out_base = Path(args.output)
    export_tiers = tier_specs if tier_specs else [("", len(rows))]
    manifest_items = []
    import hashlib

    for tier_label, tier_lim in export_tiers:
        take_n = len(rows) if tier_lim <= 0 else min(len(rows), tier_lim)
        sub_rows = rows[:take_n]
        sub_vecs = vectors[:take_n]
        for q in quants:
            suffix_parts = [p for p in (tier_label, q if (len(quants) > 1 or tier_label) else "") if p]
            if not suffix_parts:
                target = out_base
            else:
                tag_suffix = "_".join(suffix_parts)
                name = out_base.name
                if name.endswith(".nhvec.gz"):
                    stem = name[: -len(".nhvec.gz")]
                    target = out_base.with_name(f"{stem}_{tag_suffix}.nhvec.gz")
                elif name.endswith(".nhvec"):
                    stem = name[: -len(".nhvec")]
                    target = out_base.with_name(f"{stem}_{tag_suffix}.nhvec")
                else:
                    target = out_base.with_name(f"{name}_{tag_suffix}.nhvec.gz")
            write_nhvec(
                target,
                rows=sub_rows,
                vectors=sub_vecs,
                quant=q,
                model=model_name,
                provider=provider,
            )
            sha256 = hashlib.sha256(target.read_bytes()).hexdigest()
            manifest_items.append(
                {
                    "file": target.name,
                    "tier": tier_label or "default",
                    "count": take_n,
                    "dimensions": len(sub_vecs[0]),
                    "quantization": q,
                    "model": model_name,
                    "provider": provider,
                    "sizeBytes": target.stat().st_size,
                    "sha256": sha256,
                }
            )
    if tier_specs:
        manifest_path = out_base.parent / "manifest.json"
        manifest_path.write_text(
            json.dumps(
                {
                    "generatedAt": datetime.now(timezone.utc).isoformat(),
                    "sourceTags": len(rows),
                    "packs": manifest_items,
                },
                ensure_ascii=False,
                indent=2,
            ),
            encoding="utf-8",
        )
        print(f"已写入清单: {manifest_path}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
