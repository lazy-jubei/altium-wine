/* Copyright 2026 lazy-jubei. SPDX-License-Identifier: MIT
 * Prepare the embedded 3D models of an AD26 board on all processor cores.
 *
 * Advpcb.dll hands each embedded model to the model cache in
 * Altium.PCB.DataModel.dll as a stream that is unpacked while it is read. The
 * cache reads that stream four times (checksum and size, second checksum, MD5,
 * packing it again), one model after another. This library reads the packed
 * models first, unpacks each one once on a worker thread, and gives the cache
 * the same values together with the packed bytes of the board file.
 *
 * It also removes two delays that Wine makes large: every cached mesh is read
 * through a new 10 MB buffer, and building the scene invalidates the whole
 * window once for each primitive.
 *
 * Only code in memory changes, and only if every function involved is known.
 * A model that is unusual goes through Altium's own code.
 *
 * ALTIUM_PARALLEL_MODELS=0      change nothing
 * ALTIUM_PARALLEL_MODELS=check  do the work both ways and compare
 * ALTIUM_PARALLEL_MODELS=time   only measure Altium's own loop
 * ALTIUM_PARALLEL_MODELS_LOG    Windows path of a log file
 */
#define COBJMACROS
#include <windows.h>
#include <objidl.h>
#include <oleauto.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "zutil.h"

#define IMAGE 0x400000u
#define PACKED_LIMIT (2ull << 30) /* packed bytes held at once */
#define MAX_THREADS 64
#define CHUNK 65536

/* Functions of Altium 26.12.2 that are changed, called or relied on: first and
   last address at the image base, and FNV-1a of the code between them. */
static const struct {
  uint8_t library; /* 0: Advpcb.dll, 1: Altium.PCB.DataModel.dll */
  uint32_t from, to;
  uint64_t hash;
} known[] = {
    {0, 0x44de060, 0x44de0e9, 0x4e74a39d6522446f},
    {0, 0x44ddcf0, 0x44ddf06, 0x590e84788271afd7},
    {0, 0x1a86c80, 0x1a86d62, 0xa7bcff9d7b37afa6},
    {0, 0x37a36d0, 0x37a4e7a, 0x06bb9205aa8cf122},
    {0, 0x37a5980, 0x37a72d3, 0x53a3399be5f67403},
    {0, 0x37a75e0, 0x37a87d6, 0x84a8b250ccad83ac},
    {0, 0x1c4ad90, 0x1c4ade9, 0xcdd3135289f28a34},
    {0, 0x1c4a9d0, 0x1c4a9f2, 0x2ac4b217ca900337},
    {0, 0x1b23d80, 0x1b23db0, 0xe853304354e06223},
    {1, 0xe97420, 0xe97588, 0x57b8925bfe869616},
    {1, 0xe92ef0, 0xe92f9f, 0xfeb0c85b8e3751ea},
    {1, 0xe92fa0, 0xe92fb7, 0xb008d70495aee6a0},
    {1, 0xe96fd0, 0xe970ee, 0x3e9f2bacb5f99719},
    {1, 0xe97240, 0xe97376, 0x2ec9c5d7e7b73488},
    {1, 0xe97160, 0xe97240, 0xe5822b934e9c79cd},
    {1, 0xe7dec0, 0xe7dfde, 0x58121d2a2c272fc2},
    {1, 0xe7e0d0, 0xe7e14a, 0xfc37770453d4df6f},
    {1, 0xe81cf0, 0xe81d06, 0x89c4c5759847ff3a},
    {1, 0xe81df0, 0xe81df8, 0x61862bdacbe891e6},
    {1, 0xe81dc0, 0xe81dc8, 0x35e6e8e3240ab685},
    {1, 0xe81e50, 0xe81e58, 0xcae4808b4ce192ff},
    {1, 0x476fb0, 0x477090, 0xe03a72e098520f8b},
    {1, 0x4767a0, 0x476802, 0x7ad02a739386450c},
    {1, 0x4136e0, 0x413723, 0x20ba829338d264d1},
    {1, 0x410000, 0x41007b, 0x00f31c6ae43d2c4d},
    {1, 0x4100c0, 0x4100de, 0xfba4adfe4c91d646},
    {1, 0xe984f0, 0xe986b0, 0xd235f7c51102b6ac},
    {1, 0xe7b3f0, 0xe7b49b, 0x4e36550858acd97a},
};
#define LOAD_ALL 0x44de060u  /* (self, list): every model of the board */
#define LOAD_ONE 0x44ddcf0u  /* (self, record, index) */
#define LOAD_ONE_CALL 0x44de0cau
#define CHECKSUM 0xe92ef0u        /* (stream, &size) */
#define CHECKSUM_CALL 0xe97464u
#define DATA_CHECKSUM 0xe96fd0u   /* (frame of AddModel) */
#define DATA_CHECKSUM_CALL 0xe9746eu
#define DATA_MD5 0xe97240u        /* (frame of AddModel, &string) */
#define DATA_MD5_CALL 0xe9748bu
#define PACK 0xe97160u            /* (frame of AddModel) */
#define PACK_CALL_1 0xe974bdu
#define PACK_CALL_2 0xe9752du
#define BYTES_TO_HEX 0x476fb0u    /* (&string, bytes) */
#define STRING_CLEAR 0x4136e0u    /* (&string) */
#define OBJECT_CREATE 0x410000u   /* (class, 1) */
#define OBJECT_FREE 0x4100c0u     /* (object) */
#define MEMORY_STREAM_CLASS 0x4f7690u
#define READ_MODEL 0x1a86c80u     /* (self, memory stream) */
#define READ_MODEL_CALL 0x44dddb7u
#define MESH_BUFFER 0xe98597u     /* mov dword ptr [rsp + 0x20], size */
#define BUILD_SCENE 0x37a36d0u    /* (self, single) */
#define BUILD_SCENE_CALL_1 0x37a6150u
#define BUILD_SCENE_CALL_2 0x37a6347u
#define BUILD_SCENE_CALL_3 0x37a7f60u
#define INVALIDATE_CALL 0x1c4adb8u /* (window, erase) */
#define FRAME_MODEL 0x88
#define MODEL_PACKED 0x110
#define READER_STORAGE 0x80

static uint8_t *pcb, *data_model;
static enum { ON, CHECK, TIME } mode;
static FILE *log_file;
static unsigned differences;

typedef struct {
  uint8_t *packed;
  uint32_t packed_size;
  HANDLE done;
  int ready;     /* unpacked completely; the values below are valid */
  int data_own;  /* non-ASCII header: Altium finds "DATA;" itself */
  uint64_t size;
  uint32_t sum, data_sum;
  uint8_t data_md5[16];
} Model;

static Model *models;
static int model_count, worker_count, current = -1, loading = -1;
static volatile LONG next_model;
static HANDLE workers[MAX_THREADS];
static DWORD owner;

static void note(const char *format, ...) {
  if (!log_file)
    return;
  va_list args;
  va_start(args, format);
  vfprintf(log_file, format, args);
  va_end(args);
  fputc('\n', log_file);
  fflush(log_file);
}

static double milliseconds(void) {
  LARGE_INTEGER count, frequency;
  QueryPerformanceCounter(&count);
  QueryPerformanceFrequency(&frequency);
  return count.QuadPart * 1000.0 / frequency.QuadPart;
}

/* ---- MD5 (RFC 1321) ---------------------------------------------------- */
typedef struct {
  uint32_t state[4];
  uint64_t size;
  uint8_t block[64];
} Md5;

static void md5_block(uint32_t *state, const uint8_t *bytes) {
  static const uint32_t k[64] = {
      0xd76aa478, 0xe8c7b756, 0x242070db, 0xc1bdceee, 0xf57c0faf, 0x4787c62a,
      0xa8304613, 0xfd469501, 0x698098d8, 0x8b44f7af, 0xffff5bb1, 0x895cd7be,
      0x6b901122, 0xfd987193, 0xa679438e, 0x49b40821, 0xf61e2562, 0xc040b340,
      0x265e5a51, 0xe9b6c7aa, 0xd62f105d, 0x02441453, 0xd8a1e681, 0xe7d3fbc8,
      0x21e1cde6, 0xc33707d6, 0xf4d50d87, 0x455a14ed, 0xa9e3e905, 0xfcefa3f8,
      0x676f02d9, 0x8d2a4c8a, 0xfffa3942, 0x8771f681, 0x6d9d6122, 0xfde5380c,
      0xa4beea44, 0x4bdecfa9, 0xf6bb4b60, 0xbebfbc70, 0x289b7ec6, 0xeaa127fa,
      0xd4ef3085, 0x04881d05, 0xd9d4d039, 0xe6db99e5, 0x1fa27cf8, 0xc4ac5665,
      0xf4292244, 0x432aff97, 0xab9423a7, 0xfc93a039, 0x655b59c3, 0x8f0ccc92,
      0xffeff47d, 0x85845dd1, 0x6fa87e4f, 0xfe2ce6e0, 0xa3014314, 0x4e0811a1,
      0xf7537e82, 0xbd3af235, 0x2ad7d2bb, 0xeb86d391};
  static const uint8_t turn[16] = {7, 12, 17, 22, 5, 9,  14, 20,
                                   4, 11, 16, 23, 6, 10, 15, 21};
  uint32_t m[16], a = state[0], b = state[1], c = state[2], d = state[3];
  memcpy(m, bytes, 64);
  for (int i = 0; i < 64; i++) {
    uint32_t f;
    int g;
    if (i < 16) {
      f = d ^ (b & (c ^ d));
      g = i;
    } else if (i < 32) {
      f = c ^ (d & (b ^ c));
      g = (5 * i + 1) & 15;
    } else if (i < 48) {
      f = b ^ c ^ d;
      g = (3 * i + 5) & 15;
    } else {
      f = c ^ (b | ~d);
      g = (7 * i) & 15;
    }
    f += a + k[i] + m[g];
    a = d;
    d = c;
    c = b;
    int r = turn[(i >> 4) * 4 + (i & 3)];
    b += (f << r) | (f >> (32 - r));
  }
  state[0] += a;
  state[1] += b;
  state[2] += c;
  state[3] += d;
}

static void md5_add(Md5 *md5, const uint8_t *bytes, size_t size) {
  size_t held = md5->size & 63;
  md5->size += size;
  if (held) {
    size_t part = 64 - held < size ? 64 - held : size;
    memcpy(md5->block + held, bytes, part);
    bytes += part;
    size -= part;
    if (held + part < 64)
      return;
    md5_block(md5->state, md5->block);
  }
  for (; size >= 64; bytes += 64, size -= 64)
    md5_block(md5->state, bytes);
  memcpy(md5->block, bytes, size);
}

static void md5_end(Md5 *md5, uint8_t *digest) {
  static const uint8_t padding[64] = {0x80};
  uint64_t bits = md5->size * 8;
  size_t held = md5->size & 63;
  md5_add(md5, padding, held < 56 ? 56 - held : 120 - held);
  md5_add(md5, (uint8_t *)&bits, 8);
  memcpy(digest, md5->state, 16);
}

/* ---- Worker threads ----------------------------------------------------- */

/* The same weights as Altium: 1 for the first byte, then 1, 2, 3, ... */
static uint32_t weighted(const uint8_t *bytes, size_t size, uint32_t index) {
  uint32_t sum = 0;
  for (size_t i = 0; i < size; i++)
    sum += bytes[i] * (index + (uint32_t)i);
  return sum;
}

/* Unpacks a model once, in pieces, so the unpacked model is never held. */
static void unpack(Model *model, uint8_t *buffer) {
  z_stream z = {0};
  Md5 md5 = {{0x67452301, 0xefcdab89, 0x98badcfe, 0x10325476}, 0, {0}};
  uint64_t at = 0, data = UINT64_MAX;
  uint32_t sum = 0, data_sum = 0, held = 0;
  int result;
  if (inflateInit(&z) != Z_OK)
    return;
  z.next_in = model->packed;
  z.avail_in = model->packed_size;
  do {
    z.next_out = buffer + held;
    z.avail_out = CHUNK - held;
    result = inflate(&z, Z_NO_FLUSH);
    uint32_t size = CHUNK - z.avail_out;
    if ((result != Z_OK && result != Z_STREAM_END) ||
        (result == Z_OK && size == held))
      goto end;
    if (data == UINT64_MAX) {
      /* Altium searches the first 1,024 characters for "DATA;". Without a
         match, the second checksum and the MD5 start after those. */
      if (size < 1024 && result != Z_STREAM_END) {
        held = size;
        continue;
      }
      uint32_t head = size < 1024 ? size : 1024;
      data = head;
      for (uint32_t i = 0; i < head; i++)
        if (buffer[i] > 127)
          model->data_own = 1;
      for (uint32_t i = 0; i + 5 <= head; i++)
        if (!memcmp(buffer + i, "DATA;", 5)) {
          data = i;
          break;
        }
      if (size)
        sum = buffer[0];
      if (data < size)
        data_sum = buffer[data];
    }
    held = 0;
    sum += weighted(buffer, size, (uint32_t)at);
    if (at + size > data) {
      uint32_t skip = data > at ? (uint32_t)(data - at) : 0;
      data_sum += weighted(buffer + skip, size - skip,
                           (uint32_t)(at + skip - data));
      md5_add(&md5, buffer + skip, size - skip);
    }
    at += size;
  } while (result != Z_STREAM_END);
  model->size = at;
  model->sum = sum;
  model->data_sum = data_sum;
  md5_end(&md5, model->data_md5);
  /* A stream with something behind it is left to Altium. */
  model->ready = at > 0 && at < INT32_MAX && !z.avail_in;
end:
  inflateEnd(&z);
}

static DWORD WINAPI worker(void *unused) {
  (void)unused;
  uint8_t *buffer = malloc(CHUNK);
  for (;;) {
    LONG i = InterlockedIncrement(&next_model) - 1;
    if (i >= model_count)
      break;
    if (models[i].packed && buffer)
      unpack(models + i, buffer);
    SetEvent(models[i].done);
  }
  free(buffer);
  return 0;
}

static void drop_models(void) {
  current = loading = -1;
  if (!models)
    return;
  InterlockedExchange(&next_model, model_count);
  for (int i = 0; i < worker_count; i++) {
    WaitForSingleObject(workers[i], INFINITE);
    CloseHandle(workers[i]);
  }
  for (int i = 0; i < model_count; i++) {
    if (models[i].done)
      CloseHandle(models[i].done);
    free(models[i].packed);
  }
  free(models);
  models = NULL;
  model_count = worker_count = 0;
}

/* Models are the streams "0", "1", ... of the board's Models storage. */
static void read_packed(IStorage *storage, int index, Model *model,
                        uint64_t *total) {
  wchar_t text[16];
  IStream *stream = NULL;
  STATSTG stat;
  swprintf(text, 16, L"%d", index);
  BSTR name = SysAllocString(text);
  /* Advpcb calls this slot of its reader with (name, &stream). */
  typedef HRESULT(WINAPI * OpenModel)(void *, BSTR, IStream **);
  OpenModel open = *(OpenModel *)(*(uint8_t **)storage + 0xb0);
  HRESULT result = name ? open(storage, name, &stream) : E_OUTOFMEMORY;
  SysFreeString(name);
  if (FAILED(result) || !stream)
    return;
  if (SUCCEEDED(IStream_Stat(stream, &stat, STATFLAG_NONAME)) &&
      stat.cbSize.QuadPart > 8 && stat.cbSize.QuadPart < INT32_MAX &&
      *total + stat.cbSize.QuadPart <= PACKED_LIMIT) {
    uint32_t size = (uint32_t)stat.cbSize.QuadPart, got = 0;
    uint8_t *packed = malloc(size);
    while (packed && got < size) {
      ULONG part = 0;
      if (FAILED(IStream_Read(stream, packed + got, size - got, &part)) ||
          !part)
        break;
      got += part;
    }
    if (packed && got == size) {
      model->packed = packed;
      model->packed_size = size;
      *total += size;
    } else {
      free(packed);
    }
  }
  IStream_Release(stream);
}

static void prepare_models(uint8_t *reader, uint8_t *list) {
  int count = *(int *)(list + 8);
  void *storage = *(void **)(reader + READER_STORAGE);
  uint64_t total = 0;
  if (models || !storage || count < 2 || count > 100000)
    return;
  Model *prepared = calloc(count, sizeof(*prepared));
  if (!prepared)
    return;
  for (int i = 0; i < count; i++)
    if (!(prepared[i].done = CreateEventW(NULL, TRUE, FALSE, NULL))) {
      while (i--)
        CloseHandle(prepared[i].done);
      free(prepared);
      return;
    }
  for (int i = 0; i < count; i++)
    read_packed(storage, i, prepared + i, &total);
  SYSTEM_INFO system;
  GetSystemInfo(&system);
  int wanted = system.dwNumberOfProcessors;
  if (wanted > count)
    wanted = count;
  if (wanted > MAX_THREADS)
    wanted = MAX_THREADS;
  owner = GetCurrentThreadId();
  next_model = 0;
  models = prepared;
  model_count = count;
  while (worker_count < wanted &&
         (workers[worker_count] = CreateThread(NULL, 0, worker, NULL, 0, NULL)))
    worker_count++;
  if (!worker_count)
    drop_models();
  note("%d models, %llu bytes packed, %d threads", count,
       (unsigned long long)total, worker_count);
}

/* ---- Replacements ------------------------------------------------------- */

/* These are ordinary C functions, so the compiler emits the unwind data that a
   Delphi exception needs to pass through them. */
#define PCB(address) (pcb + (address)-IMAGE)
#define DATA(address) (data_model + (address)-IMAGE)

typedef struct { uint8_t *text; } String;
static void (*original_all)(uint8_t *, uint8_t *);

static Model *current_model(void) {
  return current >= 0 && GetCurrentThreadId() == owner ? models + current
                                                       : NULL;
}

static void differ(const char *what, uint64_t ours, uint64_t altium) {
  differences++;
  note("DIFFERENT model %d %s: %llu, Altium %llu", current, what,
       (unsigned long long)ours, (unsigned long long)altium);
}

static void load_all(uint8_t *reader, uint8_t *list) {
  /* A board that is loaded while another one is being loaded is left alone. */
  static volatile LONG busy;
  int mine = !InterlockedExchange(&busy, 1);
  double start = milliseconds();
  if (mine && mode != TIME)
    prepare_models(reader, list);
  __try {
    original_all(reader, list);
  } __finally {
    if (mine) {
      drop_models();
      InterlockedExchange(&busy, 0);
    }
  }
  note("%d models loaded in %.0f ms, %u differences", *(int *)(list + 8),
       milliseconds() - start, differences);
}

static void load_one(uint8_t *reader, void *record, int index) {
  void (*original)(uint8_t *, void *, int) = (void *)PCB(LOAD_ONE);
  int ours = models && GetCurrentThreadId() == owner && index >= 0 &&
             index < model_count;
  if (!ours) {
    original(reader, record, index);
    return;
  }
  WaitForSingleObject(models[index].done, INFINITE);
  loading = index;
  current = models[index].ready ? index : -1;
  __try {
    original(reader, record, index);
  } __finally {
    current = loading = -1;
    free(models[index].packed);
    models[index].packed = NULL;
  }
}

/* Fills a TMemoryStream with the packed model, which is in memory already. */
static void read_model(uint8_t *reader, uint8_t *stream) {
  void (*original)(uint8_t *, uint8_t *) = (void *)PCB(READ_MODEL);
  Model *model = loading >= 0 && models && GetCurrentThreadId() == owner
                     ? models + loading
                     : NULL;
  if (!model || !model->packed) {
    original(reader, stream);
    return;
  }
  uint8_t *type = *(uint8_t **)stream;
  if (mode == CHECK) {
    original(reader, stream);
    if (*(int64_t *)(stream + 16) != model->packed_size ||
        memcmp(*(void **)(stream + 8), model->packed, model->packed_size))
      differ("packed bytes", model->packed_size, *(int64_t *)(stream + 16));
    return;
  }
  int written = (*(int (**)(void *, const void *, int))(type + 0x20))(
      stream, model->packed, model->packed_size);
  (*(int64_t(**)(void *, int64_t, int))(type + 0x40))(stream, 0, 0);
  if (written != (int)model->packed_size)
    original(reader, stream);
}

/* While a scene is built, the window is invalidated once at the start and once
   at the end instead of once per primitive. */
static __thread int building;
static __thread HWND invalidated;
static __thread unsigned repeated;

static void invalidate(HWND window, char erase) {
  if (building && !erase && window && window == invalidated) {
    repeated++;
    return;
  }
  InvalidateRect(window, NULL, erase ? TRUE : FALSE);
  if (building && !erase && !invalidated)
    invalidated = window;
}

static void build_scene(void *self, float value) {
  void (*original)(void *, float) = (void *)PCB(BUILD_SCENE);
  double start = milliseconds();
  building++;
  __try {
    original(self, value);
  } __finally {
    if (!--building && invalidated) {
      InvalidateRect(invalidated, NULL, FALSE);
      invalidated = NULL;
    }
  }
  if (!building && repeated) {
    note("scene built in %.0f ms, %u repeated invalidations left out",
         milliseconds() - start, repeated);
    repeated = 0;
  }
}

static uint32_t checksum(void *stream, uint64_t *size) {
  uint32_t (*original)(void *, uint64_t *) = (void *)DATA(CHECKSUM);
  Model *model = current_model();
  if (!model)
    return original(stream, size);
  if (mode == CHECK) {
    uint32_t sum = original(stream, size);
    if (sum != model->sum)
      differ("checksum", model->sum, sum);
    if (*size != model->size)
      differ("size", model->size, *size);
  }
  *size = model->size;
  return model->sum;
}

static uint32_t data_checksum(uint8_t *frame) {
  uint32_t (*original)(uint8_t *) = (void *)DATA(DATA_CHECKSUM);
  Model *model = current_model();
  if (!model || model->data_own)
    return original(frame);
  if (mode == CHECK) {
    uint32_t sum = original(frame);
    if (sum != model->data_sum)
      differ("data checksum", model->data_sum, sum);
  }
  return model->data_sum;
}

static String *data_md5(uint8_t *frame, String *text) {
  String *(*original)(uint8_t *, String *) = (void *)DATA(DATA_MD5);
  void (*to_hex)(String *, const uint8_t *) = (void *)DATA(BYTES_TO_HEX);
  Model *model = current_model();
  if (!model || model->data_own)
    return original(frame, text);
  /* A constant Delphi TBytes: reference count -1, length, contents. */
  struct {
    int32_t padding, references;
    int64_t length;
    uint8_t bytes[16];
  } digest = {0, -1, 16, {0}};
  memcpy(digest.bytes, model->data_md5, 16);
  to_hex(text, digest.bytes);
  if (mode == CHECK) {
    String altium = {NULL};
    original(frame, &altium);
    if (!altium.text || !text->text ||
        wcscmp((wchar_t *)altium.text, (wchar_t *)text->text))
      differ("MD5", 0, 0);
    ((void (*)(String *))DATA(STRING_CLEAR))(&altium);
  }
  return text;
}

/* Unpacks what a TMemoryStream holds and compares it with the model. */
static int holds_model(uint8_t *stream, const Model *model) {
  uint8_t *buffer = malloc(CHUNK);
  Model held = {0};
  held.packed = *(uint8_t **)(stream + 8);
  held.packed_size = (uint32_t) * (int64_t *)(stream + 16);
  if (buffer)
    unpack(&held, buffer);
  free(buffer);
  return held.ready && held.size == model->size && held.sum == model->sum &&
         held.data_sum == model->data_sum &&
         !memcmp(held.data_md5, model->data_md5, 16);
}

static void pack(uint8_t *frame) {
  void (*original)(uint8_t *) = (void *)DATA(PACK);
  void *(*create)(void *, char) = (void *)DATA(OBJECT_CREATE);
  void (*release)(void *) = (void *)DATA(OBJECT_FREE);
  Model *model = current_model();
  if (!model) {
    original(frame);
    return;
  }
  uint8_t **stored = (uint8_t **)(*(uint8_t **)(frame + FRAME_MODEL) + MODEL_PACKED);
  if (mode == CHECK) {
    original(frame);
    if (!holds_model(*stored, model))
      differ("packed by Altium", 0, 0);
  }
  uint8_t *old = *stored;
  *stored = NULL;
  release(old);
  uint8_t *stream = create(*(void **)DATA(MEMORY_STREAM_CLASS), 1);
  *stored = stream;
  int (*write)(void *, const void *, int) =
      *(int (**)(void *, const void *, int))(*(uint8_t **)stream + 0x20);
  if (write(stream, model->packed, model->packed_size) !=
      (int)model->packed_size) {
    original(frame); /* also releases the incomplete stream */
    return;
  }
  if (mode == CHECK && !holds_model(stream, model))
    differ("stored bytes", 0, 0);
}

/* ---- Installation ------------------------------------------------------- */

static uint64_t hash_code(const uint8_t *bytes, size_t size) {
  uint64_t hash = 0xcbf29ce484222325;
  while (size--)
    hash = (hash ^ *bytes++) * 0x100000001b3;
  return hash;
}

static int image_holds(const uint8_t *image, uint32_t end) {
  const IMAGE_DOS_HEADER *dos = (const void *)image;
  const IMAGE_NT_HEADERS *nt = (const void *)(image + dos->e_lfanew);
  return nt->OptionalHeader.SizeOfImage >= end - IMAGE;
}

static int libraries_known(void) {
  for (size_t i = 0; i < sizeof(known) / sizeof(*known); i++) {
    const uint8_t *image = known[i].library ? data_model : pcb;
    if (!image_holds(image, known[i].to) ||
        hash_code(image + known[i].from - IMAGE, known[i].to - known[i].from) !=
            known[i].hash)
      return 0;
  }
  return 1;
}

static void write_code(uint8_t *at, const void *bytes, size_t size) {
  DWORD old;
  VirtualProtect(at, size, PAGE_EXECUTE_READWRITE, &old);
  memcpy(at, bytes, size);
  VirtualProtect(at, size, old, &old);
  FlushInstructionCache(GetCurrentProcess(), at, size);
}

/* Calls and jumps in the libraries reach 2 GB, so they go through a page of
   absolute jumps near the library. */
static uint8_t *page_near(uint8_t *image) {
  for (int64_t distance = 0x10000; distance < 0x70000000; distance += 0x10000)
    for (int side = -1; side < 2; side += 2) {
      uint8_t *page =
          VirtualAlloc(image + side * distance, 4096, MEM_COMMIT | MEM_RESERVE,
                       PAGE_EXECUTE_READWRITE);
      if (page)
        return page;
    }
  return NULL;
}

static uint8_t *jump(uint8_t **page, void *target) {
  uint8_t *at = *page;
  memcpy(at, "\xff\x25\0\0\0\0", 6); /* jmp [rip] */
  memcpy(at + 6, &target, 8);
  *page += 16;
  return at;
}

static void redirect(uint8_t *at, uint8_t opcode, uint8_t *target) {
  uint8_t bytes[5] = {opcode};
  int32_t distance = (int32_t)(target - (at + 5));
  memcpy(bytes + 1, &distance, 4);
  write_code(at, bytes, 5);
}

static void install(void) {
  static volatile LONG once;
  pcb = (uint8_t *)GetModuleHandleW(L"Advpcb.dll");
  data_model = (uint8_t *)GetModuleHandleW(L"Altium.PCB.DataModel.dll");
  if (!pcb || !data_model || InterlockedExchange(&once, 1))
    return;
  if (!libraries_known()) {
    note("Unknown Altium libraries; nothing changed");
    return;
  }
  uint8_t *near_pcb = page_near(pcb), *near_data = page_near(data_model);
  if (!near_pcb || !near_data) {
    note("No memory near the libraries; nothing changed");
    return;
  }
  /* The first 7 bytes are three pushes and "sub rsp, 0x40". The unwind data of
     the original function applies again once they ran. */
  original_all = (void *)near_pcb;
  memcpy(near_pcb, PCB(LOAD_ALL), 7);
  near_pcb += 7;
  jump(&near_pcb, PCB(LOAD_ALL) + 7);
  uint8_t *all = jump(&near_pcb, load_all);
  if (mode != TIME) {
    static const uint32_t mesh_buffer = 0x40000;
    write_code(DATA(MESH_BUFFER) + 4, &mesh_buffer, 4);
    uint8_t *scene = jump(&near_pcb, build_scene);
    redirect(PCB(BUILD_SCENE_CALL_1), 0xe8, scene);
    redirect(PCB(BUILD_SCENE_CALL_2), 0xe8, scene);
    redirect(PCB(BUILD_SCENE_CALL_3), 0xe8, scene);
    redirect(PCB(INVALIDATE_CALL), 0xe8, jump(&near_pcb, invalidate));
    redirect(PCB(READ_MODEL_CALL), 0xe8, jump(&near_pcb, read_model));
    redirect(PCB(LOAD_ONE_CALL), 0xe8, jump(&near_pcb, load_one));
    redirect(DATA(CHECKSUM_CALL), 0xe8, jump(&near_data, checksum));
    redirect(DATA(DATA_CHECKSUM_CALL), 0xe8, jump(&near_data, data_checksum));
    redirect(DATA(DATA_MD5_CALL), 0xe8, jump(&near_data, data_md5));
    uint8_t *packing = jump(&near_data, pack);
    redirect(DATA(PACK_CALL_1), 0xe8, packing);
    redirect(DATA(PACK_CALL_2), 0xe8, packing);
  }
  redirect(PCB(LOAD_ALL), 0xe9, all);
  note("Active in process %lu, mode %d", GetCurrentProcessId(), mode);
}

/* Both libraries are loaded on demand; their code is changed before it runs. */
typedef struct {
  ULONG flags;
  const struct { USHORT length, maximum; wchar_t *text; } *path, *name;
  void *image;
  ULONG size;
} Loaded;

static void CALLBACK library_loaded(ULONG reason, const Loaded *library,
                                    void *context) {
  (void)context;
  if (reason == 1 &&
      (!_wcsnicmp(library->name->text, L"Advpcb.dll", 10) ||
       !_wcsnicmp(library->name->text, L"Altium.PCB.DataModel.dll", 24)))
    install();
}

BOOL WINAPI DllMain(HINSTANCE instance, DWORD reason, void *reserved) {
  (void)reserved;
  if (reason != DLL_PROCESS_ATTACH)
    return TRUE;
  DisableThreadLibraryCalls(instance);
  char value[8] = "", path[MAX_PATH];
  GetEnvironmentVariableA("ALTIUM_PARALLEL_MODELS", value, sizeof(value));
  if (!strcmp(value, "0"))
    return TRUE;
  mode = !strcmp(value, "check") ? CHECK : !strcmp(value, "time") ? TIME : ON;
  DWORD length =
      GetEnvironmentVariableA("ALTIUM_PARALLEL_MODELS_LOG", path, sizeof(path));
  if (length && length < sizeof(path))
    log_file = fopen(path, "a");
  LONG(WINAPI * watch)
  (ULONG, void *, void *, void **) = (void *)GetProcAddress(
      GetModuleHandleW(L"ntdll.dll"), "LdrRegisterDllNotification");
  void *cookie;
  if (watch)
    watch(0, library_loaded, NULL, &cookie);
  install();
  return TRUE;
}

/* zlib's allocator, without the rest of zutil.c */
voidpf ZLIB_INTERNAL zcalloc(voidpf opaque, unsigned items, unsigned size) {
  (void)opaque;
  return calloc(items, size);
}
void ZLIB_INTERNAL zcfree(voidpf opaque, voidpf address) {
  (void)opaque;
  free(address);
}
