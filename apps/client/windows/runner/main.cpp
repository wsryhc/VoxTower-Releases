#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include "flutter_window.h"
#include "utils.h"

// Shortcuts start the same loopback site as Start-Local.cmd, without a
// console. The private job owns only this process, never another instance.
static HANDLE StartLocalSite() {
  std::wstring path(32768, L'\0');
  const DWORD length = GetModuleFileNameW(nullptr, path.data(),
                                          static_cast<DWORD>(path.size()));
  if (!length || length >= path.size()) return nullptr;
  path.resize(length);
  const auto directory = path.substr(0, path.find_last_of(L'\\'));
  const auto core = directory + L"\\voxtower-core.exe";
  auto command = L"\"" + core + L"\" -web \"" + directory + L"\\..\\web\"";
  HANDLE job = CreateJobObjectW(nullptr, nullptr);
  if (!job) return nullptr;
  JOBOBJECT_EXTENDED_LIMIT_INFORMATION limits{};
  limits.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
  STARTUPINFOW si{};
  si.cb = sizeof(si);
  PROCESS_INFORMATION pi{};
  if (!SetInformationJobObject(job, JobObjectExtendedLimitInformation, &limits,
                               sizeof(limits)) ||
      !CreateProcessW(core.c_str(), command.data(), nullptr, nullptr, FALSE,
                      CREATE_NO_WINDOW | CREATE_SUSPENDED, nullptr,
                      directory.c_str(), &si, &pi)) {
    CloseHandle(job);
    return nullptr;
  }
  if (!AssignProcessToJobObject(job, pi.hProcess) ||
      ResumeThread(pi.hThread) == static_cast<DWORD>(-1)) {
    TerminateProcess(pi.hProcess, 1);
  }
  CloseHandle(pi.hThread);
  CloseHandle(pi.hProcess);
  return job;
}

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");
  // On hybrid laptops, leave the high performance GPU available for games.
  project.set_gpu_preference(flutter::GpuPreference::LowPowerPreference);

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  const bool start_site = command_line_arguments.size() == 1 &&
                          command_line_arguments[0] == "--local-core";
  if (start_site) command_line_arguments.clear();
  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  if (!window.Create(L"VoxTower", origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  HANDLE site = start_site ? StartLocalSite() : nullptr;
  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  if (site) CloseHandle(site);
  ::CoUninitialize();
  return EXIT_SUCCESS;
}
