/* Copyright 2026 lazy-jubei. SPDX-License-Identifier: MIT
 * Check ole32's compound files after patch 0062.
 *
 * x86_64-w64-mingw32-clang -O2 -municode compound-file-check.c -lole32 -luuid -o check.exe
 * check.exe              random reads, writes, resizes and copies in a scratch
 *                        file in %TEMP%, compared with a copy in memory
 * check.exe FILE         also reads every stream of FILE in three ways; prints
 *                        a hash and the time. Hashes must match stock Wine.
 */
#define COBJMACROS
#include <windows.h>
#include <objbase.h>
#include <stdio.h>
#include <stdlib.h>

enum { STREAMS = 6, LIMIT = 600000, BIG = 1 << 24 };
static unsigned char mirror[STREAMS][LIMIT], buffer[LIMIT], zeros[LIMIT];
static unsigned seed;
static unsigned long long hash, total;

static unsigned pick(unsigned limit) {
  seed = seed * 1664525 + 1013904223;
  return limit ? (unsigned)(((unsigned long long)(seed >> 8) * limit) >> 24) : 0;
}

static void add(const void *data, size_t size) {
  const unsigned char *bytes = data;
  while (size--)
    hash = (hash ^ *bytes++) * 1099511628211ull;
}

static void seek(IStream *stream, unsigned position) {
  LARGE_INTEGER to = {.QuadPart = position};
  IStream_Seek(stream, to, STREAM_SEEK_SET, NULL);
}

static int random_work(const WCHAR *path, int transacted, unsigned sector) {
  STGOPTIONS options = {1, 0, sector};
  IStorage *storage;
  IStream *stream[STREAMS];
  unsigned length[STREAMS] = {0};
  int wrong = 0;
  WCHAR name[8];
  if (FAILED(StgCreateStorageEx(path, STGM_CREATE | STGM_READWRITE | STGM_SHARE_EXCLUSIVE |
                                          (transacted ? STGM_TRANSACTED : 0),
                                STGFMT_DOCFILE, 0, &options, NULL, &IID_IStorage,
                                (void **)&storage)))
    return -1;
  memset(mirror, 0, sizeof(mirror));
  for (int i = 0; i < STREAMS; i++) {
    swprintf(name, 8, L"s%d", i);
    IStorage_CreateStream(storage, name, STGM_CREATE | STGM_READWRITE | STGM_SHARE_EXCLUSIVE,
                          0, 0, &stream[i]);
  }
  for (int step = 0; step < 20000; step++) {
    int i = pick(STREAMS), action = pick(20);
    unsigned at = pick(length[i] + (pick(4) ? 1 : 9000));
    unsigned size = pick(3) ? pick(700) : pick(40000);
    ULONG done = 0;
    if (at > LIMIT - 40000)
      at = LIMIT - 40000;
    unsigned there = at >= length[i] ? 0 : min(length[i] - at, size);
    if (action < 8) {
      if (at > length[i]) { /* bytes in a gap are undefined */
        seek(stream[i], length[i]);
        IStream_Write(stream[i], zeros, at - length[i], &done);
      }
      for (unsigned j = 0; j < size; j++)
        buffer[j] = (unsigned char)pick(256);
      seek(stream[i], at);
      wrong += FAILED(IStream_Write(stream[i], buffer, size, &done)) || done != size;
      if (at > length[i])
        memset(mirror[i] + length[i], 0, at - length[i]);
      memcpy(mirror[i] + at, buffer, size);
      length[i] = max(length[i], at + size);
    } else if (action < 18) {
      seek(stream[i], at);
      IStream_Read(stream[i], buffer, size, &done);
      wrong += done != there || memcmp(buffer, mirror[i] + at, there);
    } else if (action == 18 && !pick(6)) {
      ULARGE_INTEGER to = {.QuadPart = pick(LIMIT - 50000)};
      wrong += FAILED(IStream_SetSize(stream[i], to));
      if (to.QuadPart > length[i])
        memset(mirror[i] + length[i], 0, to.QuadPart - length[i]);
      length[i] = (unsigned)to.QuadPart;
      seek(stream[i], 0);
      IStream_Write(stream[i], mirror[i], length[i], &done);
    } else if (action == 19) {
      int j = (i + 1 + pick(STREAMS - 1)) % STREAMS;
      ULARGE_INTEGER count = {.QuadPart = size}, in, out;
      seek(stream[i], at);
      seek(stream[j], 0);
      IStream_CopyTo(stream[i], stream[j], count, &in, &out);
      wrong += in.QuadPart != there || out.QuadPart != there;
      memcpy(mirror[j], mirror[i] + at, there);
      length[j] = max(length[j], there);
    }
    if (transacted && step % 3000 == 0)
      IStorage_Commit(storage, STGC_DEFAULT);
  }
  IStorage_Commit(storage, STGC_DEFAULT);
  for (int i = 0; i < STREAMS; i++)
    IStream_Release(stream[i]);
  IStorage_Release(storage);

  static const DWORD modes[] = {STGM_READWRITE | STGM_SHARE_EXCLUSIVE,
                                STGM_READ | STGM_SHARE_DENY_WRITE};
  for (int m = 0; m < 2; m++) {
    if (FAILED(StgOpenStorage(path, NULL, modes[m], NULL, 0, &storage)))
      return -1;
    for (int i = 0; i < STREAMS; i++) {
      ULONG done = 0;
      swprintf(name, 8, L"s%d", i);
      if (FAILED(IStorage_OpenStream(storage, name, NULL, STGM_READ | STGM_SHARE_EXCLUSIVE, 0,
                                     &stream[i]))) {
        wrong++;
        continue;
      }
      IStream_Read(stream[i], buffer, LIMIT, &done);
      wrong += done != length[i] || memcmp(buffer, mirror[i], done);
      IStream_Release(stream[i]);
    }
    IStorage_Release(storage);
  }
  return wrong;
}

static void read_all(IStorage *storage, int way, unsigned char *big) {
  IEnumSTATSTG *entries;
  STATSTG entry;
  if (FAILED(IStorage_EnumElements(storage, 0, NULL, 0, &entries)))
    return;
  while (IEnumSTATSTG_Next(entries, 1, &entry, NULL) == S_OK) {
    IStorage *child;
    IStream *stream, *copy;
    ULONG size;
    add(entry.pwcsName, wcslen(entry.pwcsName) * sizeof(WCHAR));
    if (entry.type == STGTY_STORAGE) {
      if (SUCCEEDED(IStorage_OpenStorage(storage, entry.pwcsName, NULL,
                                         STGM_READ | STGM_SHARE_EXCLUSIVE, NULL, 0, &child))) {
        read_all(child, way, big);
        IStorage_Release(child);
      }
    } else if (SUCCEEDED(IStorage_OpenStream(storage, entry.pwcsName, NULL,
                                             STGM_READ | STGM_SHARE_EXCLUSIVE, 0, &stream))) {
      if (way < 2) {
        do {
          IStream_Read(stream, big, way ? 1 + pick(3000) : BIG, &size);
          add(big, size);
          total += size;
        } while (size);
      } else if (SUCCEEDED(CreateStreamOnHGlobal(NULL, TRUE, &copy))) {
        ULARGE_INTEGER all = {.QuadPart = ~0ull}, in, out;
        HGLOBAL memory;
        IStream_CopyTo(stream, copy, all, &in, &out);
        GetHGlobalFromStream(copy, &memory);
        add(GlobalLock(memory), out.QuadPart);
        total += out.QuadPart;
        GlobalUnlock(memory);
        IStream_Release(copy);
      }
      IStream_Release(stream);
    }
    CoTaskMemFree(entry.pwcsName);
  }
  IEnumSTATSTG_Release(entries);
}

int wmain(int argc, WCHAR **argv) {
  WCHAR path[MAX_PATH + 32];
  int failed = 0;
  CoInitialize(NULL);
  if (argc > 1) {
    static const DWORD modes[] = {STGM_READ | STGM_SHARE_DENY_WRITE,
                                  STGM_READ | STGM_SHARE_DENY_NONE | STGM_TRANSACTED};
    static const char *ways[] = {"whole streams", "small reads", "CopyTo"};
    unsigned char *big = malloc(BIG);
    for (int m = 0; m < 2; m++)
      for (int way = 0; way < 3; way++) {
        IStorage *storage;
        DWORD start = GetTickCount();
        if (!big || FAILED(StgOpenStorage(argv[1], NULL, modes[m], NULL, 0, &storage))) {
          puts("Could not open the file");
          return 1;
        }
        hash = 1469598103934665603ull;
        total = 0;
        seed = 7;
        read_all(storage, way, big);
        IStorage_Release(storage);
        printf("%s, %s: %llu bytes, hash %016llx, %lu ms\n", m ? "shared" : "deny write",
               ways[way], total, hash, GetTickCount() - start);
      }
  }
  GetTempPathW(MAX_PATH, path);
  wcscat(path, L"compound-file-check.tmp");
  for (int transacted = 0; transacted < 2; transacted++)
    for (unsigned sector = 512; sector <= 4096; sector *= 8) {
      seed = 99 + transacted + sector;
      int wrong = random_work(path, transacted, sector);
      printf("random work, %s, %u-byte sectors: %d wrong\n", transacted ? "transacted" : "direct",
             sector, wrong);
      failed |= wrong;
    }
  DeleteFileW(path);
  return failed != 0;
}
