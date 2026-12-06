#include "gros_zlib.h"
#include <stdlib.h>
#include <zlib.h>

unsigned gros_zlib_compress(unsigned char** out, size_t* outsize,
                            const unsigned char* in, size_t insize,
                            const LodePNGCompressSettings* settings) {
    (void)settings;
    uLongf bound = compressBound((uLong)insize);
    unsigned char* buffer = (unsigned char*)malloc(bound);
    if (!buffer) return 83; /* lodepng's "memory allocation failed" */
    if (compress2(buffer, &bound, in, (uLong)insize, 9) != Z_OK) {
        free(buffer);
        return 111; /* generic zlib error */
    }
    *out = buffer;
    *outsize = bound;
    return 0;
}
