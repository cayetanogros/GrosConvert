#ifndef GROS_ZLIB_H
#define GROS_ZLIB_H

#include <stddef.h>
#include "lodepng.h"

/* zlib-format compressor for lodepng's custom_zlib hook, backed by the system zlib at level 9.
   Faster than lodepng's built-in deflate at the same ratio. */
unsigned gros_zlib_compress(unsigned char** out, size_t* outsize,
                            const unsigned char* in, size_t insize,
                            const LodePNGCompressSettings* settings);

#endif
