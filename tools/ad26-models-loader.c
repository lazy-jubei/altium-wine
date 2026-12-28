/* Copyright 2026 lazy-jubei. SPDX-License-Identifier: MIT
 * Load the model helper into AD26 as soon as X2.EXE starts, before it opens a
 * board. The helper checks Altium's libraries itself.
 */
#include <stdint.h>
#include <stdio.h>
#include <windows.h>
#include <tlhelp32.h>
#include <wchar.h>

static DWORD find_editor(void) {
  DWORD pid = 0;
  HANDLE snapshot = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
  if (snapshot == INVALID_HANDLE_VALUE)
    return 0;
  PROCESSENTRY32W p = {.dwSize = sizeof(p)};
  if (Process32FirstW(snapshot, &p))
    do {
      if (!_wcsicmp(p.szExeFile, L"X2.EXE"))
        pid = p.th32ProcessID;
    } while (Process32NextW(snapshot, &p));
  CloseHandle(snapshot);
  return pid;
}

/* LoadLibraryW has the same address in every process once kernel32 is there. */
static int ready(DWORD pid) {
  HANDLE snapshot = CreateToolhelp32Snapshot(TH32CS_SNAPMODULE, pid);
  if (snapshot == INVALID_HANDLE_VALUE)
    return 0;
  MODULEENTRY32W m = {.dwSize = sizeof(m)};
  int found = 0;
  if (Module32FirstW(snapshot, &m))
    do {
      if (!_wcsicmp(m.szModule, L"kernel32.dll"))
        found = m.hModule == GetModuleHandleW(L"kernel32.dll");
    } while (Module32NextW(snapshot, &m));
  CloseHandle(snapshot);
  return found;
}

static int load(DWORD pid, const wchar_t *path) {
  HANDLE process = OpenProcess(PROCESS_CREATE_THREAD | PROCESS_VM_OPERATION |
                                   PROCESS_VM_WRITE | PROCESS_QUERY_INFORMATION,
                               FALSE, pid);
  if (!process)
    return 0;
  SIZE_T size = (wcslen(path) + 1) * sizeof(wchar_t);
  void *remote = VirtualAllocEx(process, NULL, size, MEM_COMMIT | MEM_RESERVE,
                                PAGE_READWRITE);
  DWORD module = 0;
  HANDLE thread = NULL;
  if (remote && WriteProcessMemory(process, remote, path, size, NULL))
    thread = CreateRemoteThread(process, NULL, 0,
                                (LPTHREAD_START_ROUTINE)(uintptr_t)LoadLibraryW,
                                remote, 0, NULL);
  if (thread) {
    if (WaitForSingleObject(thread, 60000) == WAIT_OBJECT_0)
      GetExitCodeThread(thread, &module);
    else
      remote = NULL; /* LoadLibrary may still be reading the path. */
    CloseHandle(thread);
  }
  if (remote)
    VirtualFreeEx(process, remote, 0, MEM_RELEASE);
  CloseHandle(process);
  return module != 0;
}

int wmain(int argc, wchar_t **argv) {
  if (argc != 2 || GetFileAttributesW(argv[1]) == INVALID_FILE_ATTRIBUTES) {
    fputs("Usage: ad26-models-loader.exe FULL_WINDOWS_DLL_PATH\n", stderr);
    return 2;
  }
  for (unsigned i = 0; i < 2400; i++) {
    DWORD pid = find_editor();
    if (pid && ready(pid)) {
      int loaded = load(pid, argv[1]);
      printf("AD26 model helper %s process %lu\n",
             loaded ? "loaded into" : "could not be loaded into", pid);
      return !loaded;
    }
    Sleep(50);
  }
  fputs("X2.EXE did not start within two minutes\n", stderr);
  return 1;
}
