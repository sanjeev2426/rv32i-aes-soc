/* Byte-oriented software AES-128 encryption (FIPS-197), used as the
 * software baseline and as an independent check of the accelerator. */
#include <stdint.h>
#include "aes_sbox.h"

static uint8_t xt(uint8_t b) { return (uint8_t)((b << 1) ^ ((b & 0x80) ? 0x1b : 0x00)); }

void aes128_encrypt_sw(const uint8_t key[16], const uint8_t in[16], uint8_t out[16])
{
    uint8_t rk[16], s[16], t[16];
    uint8_t rcon = 1;
    int i, r, c;

    for (i = 0; i < 16; i++) { rk[i] = key[i]; s[i] = in[i] ^ key[i]; }

    for (r = 1; r <= 10; r++) {
        /* next round key */
        uint8_t k0 = AES_SBOX[rk[13]] ^ rcon, k1 = AES_SBOX[rk[14]],
                k2 = AES_SBOX[rk[15]],        k3 = AES_SBOX[rk[12]];
        rk[0] ^= k0; rk[1] ^= k1; rk[2] ^= k2; rk[3] ^= k3;
        for (i = 4; i < 16; i++) rk[i] ^= rk[i - 4];
        rcon = xt(rcon);

        /* SubBytes + ShiftRows: byte (row, col) <- (row, col + row) */
        for (c = 0; c < 4; c++)
            for (i = 0; i < 4; i++)
                t[4 * c + i] = AES_SBOX[s[4 * ((c + i) & 3) + i]];

        if (r != 10) {               /* MixColumns */
            for (c = 0; c < 4; c++) {
                uint8_t a0 = t[4 * c], a1 = t[4 * c + 1], a2 = t[4 * c + 2], a3 = t[4 * c + 3];
                uint8_t all = a0 ^ a1 ^ a2 ^ a3;
                s[4 * c]     = a0 ^ all ^ xt(a0 ^ a1);
                s[4 * c + 1] = a1 ^ all ^ xt(a1 ^ a2);
                s[4 * c + 2] = a2 ^ all ^ xt(a2 ^ a3);
                s[4 * c + 3] = a3 ^ all ^ xt(a3 ^ a0);
            }
        } else {
            for (i = 0; i < 16; i++) s[i] = t[i];
        }
        for (i = 0; i < 16; i++) s[i] ^= rk[i];
    }
    for (i = 0; i < 16; i++) out[i] = s[i];
}
