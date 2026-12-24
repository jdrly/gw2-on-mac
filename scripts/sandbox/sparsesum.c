/* sparsesum <file>...: what a file holds, without hashing its zeros. For each file it writes to
   stdout its size and, for each 64 KiB block that isn't all zero, the block's offset, its length and
   its bytes. Every byte of the file is read, so two files give the same output exactly when they have
   the same size and the same bytes. The sandbox's stand-in Gw2.dat is over 1 GB of zeros, which
   shasum takes about 5 s for each time (docs/adr/0047); a shasum of this output takes none.
   Any file it can't read whole ends it with 1. */
#include <stdio.h>
#include <string.h>

#define BLOCK 65536
static unsigned char buf[BLOCK];
static const unsigned char zero[BLOCK];

int main(int argc, char **argv) {
  if (argc < 2) return 1;
  for (int i = 1; i < argc; i++) {
    unsigned long long at = 0;
    size_t n;
    FILE *f = fopen(argv[i], "rb");
    if (!f) { perror(argv[i]); return 1; }
    while ((n = fread(buf, 1, BLOCK, f)) > 0) {
      if (memcmp(buf, zero, n) != 0) {
        printf("@%llu+%zu\n", at, n);
        if (fwrite(buf, 1, n, stdout) != n) return 1;
      }
      at += n;
    }
    if (ferror(f)) { perror(argv[i]); return 1; }
    fclose(f);
    printf("=%llu\n", at);
  }
  return fflush(stdout) != 0 || ferror(stdout);
}
