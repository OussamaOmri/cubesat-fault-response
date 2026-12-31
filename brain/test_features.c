/* Runs the C feature extractor and model on every segment of ml/out/segments.bin (see ml/check_c.py).
 * segments.bin: int32 count; per segment: int32 len, float64 duration, len x float64 values. Outputs are float32. */
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include "features.h"
#include "model_gbt.h"

int main(int argc, char **argv)
{
    if (argc != 4) { fprintf(stderr, "usage: %s segments.bin features.bin proba.bin\n", argv[0]); return 2; }
    FILE *in = fopen(argv[1], "rb"), *out = fopen(argv[2], "wb"), *pout = fopen(argv[3], "wb");
    if (!in || !out || !pout) { perror("open"); return 2; }
    int32_t nseg;
    if (fread(&nseg, 4, 1, in) != 1) return 2;
    static feat_state_t st;
    for (int i = 0; i < nseg; i++) {
        int32_t len; double dur;
        if (fread(&len, 4, 1, in) != 1 || fread(&dur, 8, 1, in) != 1) return 2;
        feat_init(&st);
        for (int j = 0; j < len; j++) {
            double v;
            if (fread(&v, 8, 1, in) != 1) return 2;
            feat_push(&st, (float)v);
        }
        if (st.overflow) { fprintf(stderr, "segment %d overflow\n", i); return 3; }
        float f[N_FEATURES];
        feat_finish(&st, (float)dur, f);
        fwrite(f, sizeof f, 1, out);
        float p = gbt_predict_proba(f);
        fwrite(&p, sizeof p, 1, pout);
    }
    fclose(out); fclose(pout);
    return 0;
}
