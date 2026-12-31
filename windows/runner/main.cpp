#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>
#include <shobjidl.h>

#include "flutter_window.h"
#include "utils.h"

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  constexpr auto title = L"\u0633\u064E\u0643\u0650\u064A\u0646\u0629";
  // Only one UI writes the profile per interactive session. The reminder
  // helper and desktop widget have their own independent lifetimes.
  HANDLE guard = CreateMutexW(nullptr, TRUE, L"Local\\Sakinah.Flutter.UI");
  if (guard && GetLastError() == ERROR_ALREADY_EXISTS) {
    for (int attempt = 0; attempt < 100; ++attempt) {
      HWND previous = FindWindowW(L"FLUTTER_RUNNER_WIN32_WINDOW", title);
      if (previous && IsWindowVisible(previous)) {
        if (IsIconic(previous)) ShowWindowAsync(previous, SW_RESTORE);
        SetForegroundWindow(previous);
        CloseHandle(guard);
        return EXIT_SUCCESS;
      }
      DWORD state = WaitForSingleObject(guard, 50);
      if (state == WAIT_OBJECT_0 || state == WAIT_ABANDONED) break;
      if (attempt == 99) {
        CloseHandle(guard);
        return EXIT_FAILURE;
      }
    }
  }
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
  ::SetCurrentProcessExplicitAppUserModelID(L"Sakinah.Flutter.Desktop");

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  if (!window.Create(title, origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  return EXIT_SUCCESS;
}
