import fs from 'node:fs';
import path from 'node:path';
import { DatabaseSync } from 'node:sqlite';

export const schemaSql = fs.readFileSync(
  path.resolve(import.meta.dirname, '../../schema.sql'),
  'utf8',
);

export const TEST_TOKEN = 'unit-test-sync-token-value';

export function makeEnv(db) {
  return {
    DB: db,
    SYNC_TOKEN: TEST_TOKEN,
  };
}

export function authedRequest(urlPath, init = {}) {
  const headers = new Headers(init.headers || {});
  headers.set('Authorization', `Bearer ${TEST_TOKEN}`);
  return new Request(`https://sync.example.com${urlPath}`, {
    ...init,
    headers,
  });
}

export async function sha256Hex(bytes) {
  const digest = await crypto.subtle.digest('SHA-256', bytes);
  return Array.from(new Uint8Array(digest))
    .map((b) => b.toString(16).padStart(2, '0'))
    .join('');
}

export function createD1Mock(sql = schemaSql) {
  const sqlite = new DatabaseSync(':memory:');
  sqlite.exec(sql);

  function returnsRows(querySql) {
    return (
      /^\s*(SELECT|PRAGMA|WITH)\b/i.test(querySql) ||
      /\bRETURNING\b/i.test(querySql)
    );
  }

  function execStatementSync(querySql, params) {
    const stmt = sqlite.prepare(querySql);
    if (returnsRows(querySql)) {
      const results = stmt.all(...params);
      return { success: true, results };
    }
    const info = stmt.run(...params);
    return { success: true, results: [], meta: info };
  }

  class BoundStmt {
    constructor(querySql, params) {
      this.sql = querySql;
      this.params = params;
    }

    async first() {
      const stmt = sqlite.prepare(this.sql);
      const row = stmt.get(...this.params);
      return row ?? null;
    }

    async all() {
      const stmt = sqlite.prepare(this.sql);
      const results = stmt.all(...this.params);
      return { results };
    }

    async run() {
      const stmt = sqlite.prepare(this.sql);
      const info = stmt.run(...this.params);
      return { success: true, meta: info };
    }
  }

  return {
    _sqlite: sqlite,
    prepare(querySql) {
      return {
        bind(...params) {
          return new BoundStmt(querySql, params);
        },
        first() {
          return new BoundStmt(querySql, []).first();
        },
        all() {
          return new BoundStmt(querySql, []).all();
        },
        run() {
          return new BoundStmt(querySql, []).run();
        },
      };
    },
    async batch(statements) {
      if (!statements || statements.length === 0) return [];
      const results = [];
      sqlite.exec('BEGIN');
      try {
        for (const s of statements) {
          results.push(execStatementSync(s.sql, s.params));
        }
        sqlite.exec('COMMIT');
      } catch (err) {
        sqlite.exec('ROLLBACK');
        throw err;
      }
      return results;
    },
  };
}

function estimateRawStatementParamBytes(rawStmt) {
  let bytes = 0;
  for (const param of rawStmt?.params || []) {
    if (typeof param === 'string') {
      bytes += Buffer.byteLength(param, 'utf8');
    } else if (param !== null && param !== undefined) {
      bytes += String(param).length;
    }
  }
  return bytes;
}

export function createInstrumentedD1(baseDb) {
  const stats = {
    totalRoundTrips: 0,
    batchCalls: 0,
    batchSizes: [],
    batchParamBytes: [],
    batchSqls: [],
    singleCalls: 0,
    inFlight: 0,
    maxConcurrent: 0,
    reset() {
      this.totalRoundTrips = 0;
      this.batchCalls = 0;
      this.batchSizes = [];
      this.batchParamBytes = [];
      this.batchSqls = [];
      this.singleCalls = 0;
      this.inFlight = 0;
      this.maxConcurrent = 0;
    },
  };

  async function track(kind, fn) {
    stats.totalRoundTrips++;
    if (kind === 'batch') stats.batchCalls++;
    else stats.singleCalls++;
    stats.inFlight++;
    if (stats.inFlight > stats.maxConcurrent) {
      stats.maxConcurrent = stats.inFlight;
    }
    try {
      await new Promise((resolve) => setImmediate(resolve));
      return await fn();
    } finally {
      stats.inFlight--;
    }
  }

  function wrapBoundStmt(rawStmt) {
    return {
      _raw: rawStmt,
      first: () => track('single', () => rawStmt.first()),
      all: () => track('single', () => rawStmt.all()),
      run: () => track('single', () => rawStmt.run()),
    };
  }

  const db = {
    _sqlite: baseDb._sqlite,
    prepare(sql) {
      const prepared = baseDb.prepare(sql);
      return {
        bind(...params) {
          return wrapBoundStmt(prepared.bind(...params));
        },
        first: () => track('single', () => prepared.first()),
        all: () => track('single', () => prepared.all()),
        run: () => track('single', () => prepared.run()),
      };
    },
    batch(statements) {
      stats.batchSizes.push(statements.length);
      const rawStatements = statements.map((s) => s?._raw ?? s);
      stats.batchParamBytes.push(
        rawStatements.reduce(
          (sum, s) => sum + estimateRawStatementParamBytes(s),
          0,
        ),
      );
      stats.batchSqls.push(rawStatements.map((s) => s?.sql ?? ''));
      return track('batch', () => baseDb.batch(rawStatements));
    },
  };

  return { db, stats };
}
