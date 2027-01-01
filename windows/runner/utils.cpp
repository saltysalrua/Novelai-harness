#include "utils.h"

#include <flutter_windows.h>
#include <io.h>
#include <shlobj_core.h>
#include <stdio.h>
#include <windows.h>

#include <filesystem>
#include <fstream>
#include <iostream>

void CreateAndAttachConsole() {
  if (::AllocConsole()) {
    FILE *unused;
    if (freopen_s(&unused, "CONOUT$", "w", stdout)) {
      _dup2(_fileno(stdout), 1);
    }
    if (freopen_s(&unused, "CONOUT$", "w", stderr)) {
      _dup2(_fileno(stdout), 2);
    }
    std::ios::sync_with_stdio();
    FlutterDesktopResyncOutputStreams();
  }
}

std::vector<std::string> GetCommandLineArguments() {
  // Convert the UTF-16 command line arguments to UTF-8 for the Engine to use.
  int argc;
  wchar_t** argv = ::CommandLineToArgvW(::GetCommandLineW(), &argc);
  if (argv == nullptr) {
    return std::vector<std::string>();
  }

  std::vector<std::string> command_line_arguments;

  // Skip the first argument as it's the binary name.
  for (int i = 1; i < argc; i++) {
    command_line_arguments.push_back(Utf8FromUtf16(argv[i]));
  }

  ::LocalFree(argv);

  return command_line_arguments;
}

std::string Utf8FromUtf16(const wchar_t* utf16_string) {
  if (utf16_string == nullptr) {
    return std::string();
  }
  // First, find the length of the string with a safe upper bound (CWE-126).
  // UNICODE_STRING_MAX_CHARS (32767) is the maximum length of a UNICODE_STRING.
  int input_length = static_cast<int>(wcsnlen(utf16_string, UNICODE_STRING_MAX_CHARS));
  // Now use that bounded length to determine the required buffer size.
  // When an explicit length is passed, WideCharToMultiByte does not include
  // the null terminator in its returned size.
  int target_length = ::WideCharToMultiByte(
      CP_UTF8, WC_ERR_INVALID_CHARS, utf16_string,
      input_length, nullptr, 0, nullptr, nullptr);
  std::string utf8_string;
  if (target_length == 0 || static_cast<size_t>(target_length) > utf8_string.max_size()) {
    return utf8_string;
  }
  utf8_string.resize(target_length);
  int converted_length = ::WideCharToMultiByte(
      CP_UTF8, WC_ERR_INVALID_CHARS, utf16_string,
      input_length, utf8_string.data(), target_length, nullptr, nullptr);
  if (converted_length == 0) {
    return std::string();
  }
  return utf8_string;
}

namespace {

namespace fs = std::filesystem;

bool HasSubstantialUserData(const fs::path& dir) {
  static constexpr const wchar_t* kAnchors[] = {
      L"prompt_library.json",
      L"cloud_sync_state.json",
      L"cloud_sync_history.json",
      L"agent_workspace",
      L"skill_packages",
  };
  std::error_code ec;
  for (const wchar_t* name : kAnchors) {
    if (fs::exists(dir / name, ec) && !ec) {
      return true;
    }
    ec.clear();
  }
  return false;
}

bool CopyTreeSafe(const fs::path& src,
                  const fs::path& dst,
                  bool overwrite_existing) {
  std::error_code ec;
  if (!fs::exists(dst, ec)) {
    fs::create_directories(dst, ec);
    if (ec) {
      return false;
    }
  }

  bool all_ok = true;
  const fs::copy_options file_opts =
      overwrite_existing ? fs::copy_options::overwrite_existing
                         : fs::copy_options::skip_existing;

  fs::recursive_directory_iterator it(
      src, fs::directory_options::skip_permission_denied, ec);
  if (ec) {
    return false;
  }

  const fs::recursive_directory_iterator end;
  while (it != end) {
    const fs::path current = it->path();
    std::error_code rel_ec;
    const fs::path rel = fs::relative(current, src, rel_ec);
    if (rel_ec || rel.empty()) {
      it.increment(ec);
      if (ec) {
        all_ok = false;
        break;
      }
      continue;
    }

    const std::wstring top = rel.begin()->wstring();
    if (top == L".migrated_from_novelai_harness" ||
        top == L".pre_migration_backup") {
      if (it->is_directory(rel_ec)) {
        it.disable_recursion_pending();
      }
      it.increment(ec);
      if (ec) {
        all_ok = false;
        break;
      }
      continue;
    }

    const fs::path dest_path = dst / rel;
    std::error_code status_ec;
    if (it->is_directory(status_ec)) {
      if (!fs::exists(dest_path, status_ec)) {
        fs::create_directories(dest_path, status_ec);
        if (status_ec) {
          all_ok = false;
        }
      }
    } else if (it->is_regular_file(status_ec)) {
      const fs::path parent = dest_path.parent_path();
      if (!parent.empty() && !fs::exists(parent, status_ec)) {
        fs::create_directories(parent, status_ec);
      }
      std::error_code copy_ec;
      fs::copy_file(current, dest_path, file_opts, copy_ec);
      if (copy_ec) {
        all_ok = false;
      }
    }

    it.increment(ec);
    if (ec) {
      all_ok = false;
      break;
    }
  }
  return all_ok;
}

void BackupExistingTopLevelFiles(const fs::path& target_dir) {
  std::error_code ec;
  if (!fs::exists(target_dir, ec) || ec) {
    return;
  }
  const fs::path backup_dir = target_dir / L".pre_migration_backup";
  for (const auto& entry : fs::directory_iterator(target_dir, ec)) {
    if (ec) {
      break;
    }
    std::error_code entry_ec;
    if (!entry.is_regular_file(entry_ec) || entry_ec) {
      continue;
    }
    const std::wstring filename = entry.path().filename().wstring();
    if (filename == L".migrated_from_novelai_harness") {
      continue;
    }
    if (!fs::exists(backup_dir, entry_ec)) {
      fs::create_directories(backup_dir, entry_ec);
      if (entry_ec) {
        return;
      }
    }
    fs::copy_file(entry.path(), backup_dir / filename,
                  fs::copy_options::skip_existing, entry_ec);
  }
}

}  // namespace

void MigrateLegacyAppDataIfNeeded() {
  PWSTR raw_appdata = nullptr;
  const HRESULT hr = ::SHGetKnownFolderPath(
      FOLDERID_RoamingAppData, KF_FLAG_DEFAULT, nullptr, &raw_appdata);
  if (FAILED(hr) || raw_appdata == nullptr) {
    return;
  }
  const fs::path appdata_root(raw_appdata);
  ::CoTaskMemFree(raw_appdata);

  const fs::path company_dir = appdata_root / L"com.novelai.harness";
  const fs::path legacy_dir = company_dir / L"novelai_harness";
  const fs::path target_dir = company_dir / L"SaltToast";
  const fs::path sentinel = target_dir / L".migrated_from_novelai_harness";

  std::error_code ec;
  if (!fs::exists(legacy_dir, ec) || !fs::is_directory(legacy_dir, ec)) {
    return;
  }
  if (fs::exists(sentinel, ec) && !ec) {
    return;
  }

  const bool target_exists = fs::exists(target_dir, ec) && !ec;
  const bool target_has_user_data =
      target_exists && HasSubstantialUserData(target_dir);

  if (target_exists && !target_has_user_data) {
    BackupExistingTopLevelFiles(target_dir);
  }

  // Upgrade or shell-target: restore legacy data (overwrite default shell files
  // while keeping legacy_dir untouched as a read-only backup).
  // If target already has substantial SaltToast data, only fill missing files.
  const bool overwrite_existing = !target_has_user_data;
  const bool copied_ok =
      CopyTreeSafe(legacy_dir, target_dir, overwrite_existing);

  // Confirm critical legacy files exist in target before writing sentinel.
  bool critical_ok = copied_ok;
  for (const wchar_t* critical :
       {L"shared_preferences.json", L"flutter_secure_storage.dat"}) {
    ec.clear();
    if (fs::exists(legacy_dir / critical, ec) && !ec) {
      ec.clear();
      if (!fs::exists(target_dir / critical, ec) || ec) {
        critical_ok = false;
      }
    }
  }

  if (critical_ok) {
    std::ofstream marker(sentinel, std::ios::out | std::ios::trunc);
    if (marker.is_open()) {
      marker << "migrated_from=novelai_harness\n";
    }
  }
}
