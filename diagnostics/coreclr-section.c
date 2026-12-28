/* Exercise the 64-bit CoreCLR section pattern without installing .NET or Altium. */
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <stdio.h>
#include <stdint.h>
#include <string.h>

#define RESERVATION (2ULL << 40)
#define VIEW 0x10000
#define CHECK(cond) do { if (!(cond)) { fprintf(stderr, "Failed at line %d: %s (error %lu)\n", \
    __LINE__, #cond, GetLastError()); return 1; } } while (0)

struct section_info {
    PVOID base;
    ULONG attributes;
    LARGE_INTEGER size;
};
typedef LONG (NTAPI *query_section_fn)(HANDLE, ULONG, void *, SIZE_T, SIZE_T *);

static BYTE *map(HANDLE section, uint64_t offset, DWORD access)
{
    return MapViewOfFile(section, access, (DWORD)(offset >> 32), (DWORD)offset, VIEW);
}

int main(int argc, char **argv)
{
    const DWORD rw = FILE_MAP_READ | FILE_MAP_WRITE;
    const uint64_t high = (5ULL << 30) + VIEW;
    struct section_info info = {0};
    query_section_fn query = (query_section_fn)(void *)GetProcAddress(
        GetModuleHandleW(L"ntdll.dll"), "NtQuerySection");
    HANDLE section;
    BYTE *lo, *hi, *alias, *middle;
    DWORD old;

    CHECK(sizeof(void *) == 8 && query);
    section = CreateFileMappingW(INVALID_HANDLE_VALUE, NULL,
        PAGE_EXECUTE_READWRITE | SEC_RESERVE, (DWORD)(RESERVATION >> 32), 0, NULL);
    CHECK(section);
    CHECK(!query(section, 0, &info, sizeof(info), NULL));
    CHECK(info.size.QuadPart == RESERVATION && (info.attributes & SEC_RESERVE));

    lo = map(section, 0, rw | FILE_MAP_EXECUTE);
    CHECK(lo && VirtualAlloc(lo, VIEW, MEM_COMMIT, PAGE_READWRITE) == lo);
    lo[0] = 17;
    CHECK(VirtualProtect(lo, VIEW, PAGE_EXECUTE_READ, &old));

    /* Map beyond both the initial backing file and the 32-bit offset limit. */
    hi = map(section, high, rw | FILE_MAP_EXECUTE);
    CHECK(hi && VirtualAlloc(hi, VIEW, MEM_COMMIT, PAGE_READWRITE) == hi);
    CHECK(!hi[0] && !hi[VIEW - 1]);
    hi[VIEW - 1] = 37;
    CHECK(VirtualProtect(hi, VIEW, PAGE_EXECUTE_READ, &old));
    alias = map(section, high, rw);
    CHECK(alias && VirtualAlloc(alias, VIEW, MEM_COMMIT, PAGE_READWRITE) == alias);
    CHECK(alias[VIEW - 1] == 37);
    alias[0] = 83;
    CHECK(hi[0] == 83 && lo[0] == 17);

    /* Registering a lower view must never shrink the file under a higher view. */
    middle = map(section, 128ULL << 20, rw);
    CHECK(middle && VirtualAlloc(middle, VIEW, MEM_COMMIT, PAGE_READWRITE) == middle);
    middle[0] = 61;
    CHECK(!map(section, RESERVATION, rw));
    CHECK(!query(section, 0, &info, sizeof(info), NULL) && info.size.QuadPart == RESERVATION);
    if (argc == 2 && !strcmp(argv[1], "--hold"))
    {
        puts("Holding views for 10 seconds for host-side file size inspection");
        fflush(stdout);
        Sleep(10000);
    }
    CHECK(CloseHandle(section));
    CHECK(UnmapViewOfFile(alias));
    CHECK(hi[0] == 83 && hi[VIEW - 1] == 37 && lo[0] == 17 && middle[0] == 61);
    CHECK(UnmapViewOfFile(hi) && UnmapViewOfFile(middle) && UnmapViewOfFile(lo));
    puts("PASS: 2 TiB reservation, offsets above 4 GiB, shared views, bounds and lifetime");
    return 0;
}
