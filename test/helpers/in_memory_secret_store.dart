import 'package:novelai_harness/data/services/secret_store.dart';

/// 进程内内存 [SecretStore] 测试替身，支持读写计数与故障注入。
class InMemorySecretStore implements SecretStore {
  InMemorySecretStore([Map<String, String>? backingStore])
    : _store = backingStore ?? <String, String>{};

  final Map<String, String> _store;

  int readCount = 0;
  int readAllCount = 0;
  int writeCount = 0;
  int deleteCount = 0;
  bool failNextWrite = false;
  bool failReadAll = false;
  final Set<String> failingReadKeys = <String>{};

  void resetCounts() {
    readCount = 0;
    readAllCount = 0;
    writeCount = 0;
    deleteCount = 0;
  }

  @override
  Future<String?> read(String key) async {
    readCount++;
    if (failingReadKeys.contains(key)) {
      throw SecretStoreException('simulated corrupted key: $key');
    }
    return _store[key];
  }

  @override
  Future<Map<String, String>> readAll() async {
    readAllCount++;
    if (failReadAll) {
      throw const SecretStoreException('simulated readAll corruption');
    }
    return Map<String, String>.of(_store);
  }

  @override
  Future<void> write(String key, String value) async {
    writeCount++;
    if (failNextWrite) {
      failNextWrite = false;
      throw const SecretStoreException('simulated keystore write failure');
    }
    _store[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    deleteCount++;
    _store.remove(key);
  }
}
