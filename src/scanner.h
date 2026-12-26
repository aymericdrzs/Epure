#ifndef SCANNER_H
#define SCANNER_H
#include <stdint.h>
#include <stdbool.h>

typedef enum { CS_DIR = 0, CS_FILE = 1, CS_DENIED = 2 } cs_kind;
typedef void (*cs_callback)(void *ctx, cs_kind kind, const char *path, uint64_t size);

typedef struct {
    volatile uint64_t bytes;   // progression, lue par l'interface
    volatile uint64_t files;
    volatile bool cancel;
} cs_progress;

/// Parcourt `root` une seule fois, sans changer de volume, sans suivre les liens
/// et sans télécharger les fichiers restés dans le cloud.
uint64_t cs_scan(const char *root, uint64_t min_dir, uint64_t min_file,
                 cs_progress *progress, cs_callback cb, void *ctx);

/// Octets réellement occupés par le volume contenant `path` (0 si inconnu).
uint64_t cs_volume_used(const char *path);

/// Somme de contrôle CRC-32 d'un fichier, comme dans les archives .zip.
uint32_t cs_crc32(const char *path, bool *ok, const cs_progress *progress);
#endif
