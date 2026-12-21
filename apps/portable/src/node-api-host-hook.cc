/** MinGW delay-load hook: bind Node-API to the executable that loaded this addon. */

#include <windows.h>
#include <delayimp.h>
#include <string.h>

static FARPROC WINAPI dsh_node_host_hook(unsigned event, PDelayLoadInfo info) {
  if (event != dliNotePreLoadLibrary || _stricmp(info->szDll, "node.exe") != 0) return NULL;
  return reinterpret_cast<FARPROC>(GetModuleHandleW(NULL));
}

extern "C" PfnDliHook __pfnDliNotifyHook2 = dsh_node_host_hook;
