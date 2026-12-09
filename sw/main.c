/* SoC self-test firmware. Results are printed on the UART; the final status
 * is written to GPIO_OUT: 0x600D00nn = all nn tests passed, 0xBAD000nn = test nn failed. */
#include <stdint.h>
#include "soc.h"

void aes128_encrypt_sw(const uint8_t key[16], const uint8_t in[16], uint8_t out[16]);

/* ------------------------------------------------------------------ UART */
static void putc_(char c) { while (!(UART_STATUS & 1)) ; UART_TXDATA = (uint8_t)c; }
static void puts_(const char *s) { while (*s) putc_(*s++); }
static void puthex(uint32_t v, int digits)
{
    for (int i = digits - 1; i >= 0; i--) putc_("0123456789abcdef"[(v >> (4 * i)) & 15]);
}
static void putdec(uint32_t v)
{
    char b[11]; int n = 0;
    do { uint32_t q = 0, r = v;                 /* divide by 10 without M extension */
         while (r >= 10) { r -= 10; q++; }
         b[n++] = (char)('0' + r); v = q; } while (v);
    while (n) putc_(b[--n]);
}

static int tests_run;
static void result(const char *name, int ok)
{
    tests_run++;
    puts_(ok ? "PASS  " : "FAIL  "); puts_(name); putc_('\n');
    if (!ok) { GPIO_OE = 0xFFFFFFFFu; GPIO_OUT = 0xBAD00000u | (uint32_t)tests_run; for (;;) ; }
}

/* ------------------------------------------------------------------- AES */
static uint32_t be32(const uint8_t *p)
{
    return ((uint32_t)p[0] << 24) | ((uint32_t)p[1] << 16) | ((uint32_t)p[2] << 8) | p[3];
}
static void aes_hw(const uint8_t key[16], const uint8_t in[16], uint8_t out[16])
{
    for (int i = 0; i < 4; i++) { AES_KEY(i) = be32(key + 4 * i); AES_DIN(i) = be32(in + 4 * i); }
    AES_CTRL = 1;
    while (!(AES_STATUS & 1)) ;
    for (int i = 0; i < 4; i++) {
        uint32_t w = AES_DOUT(i);
        out[4 * i] = (uint8_t)(w >> 24); out[4 * i + 1] = (uint8_t)(w >> 16);
        out[4 * i + 2] = (uint8_t)(w >> 8); out[4 * i + 3] = (uint8_t)w;
    }
}
static int eq16(const uint8_t *a, const uint8_t *b)
{
    for (int i = 0; i < 16; i++) if (a[i] != b[i]) return 0;
    return 1;
}

/* FIPS-197 C.1 and SP 800-38A F.1.1 (ECB-AES128) */
static const uint8_t KAT[5][3][16] = {
    {{0x00,0x01,0x02,0x03,0x04,0x05,0x06,0x07,0x08,0x09,0x0a,0x0b,0x0c,0x0d,0x0e,0x0f},
     {0x00,0x11,0x22,0x33,0x44,0x55,0x66,0x77,0x88,0x99,0xaa,0xbb,0xcc,0xdd,0xee,0xff},
     {0x69,0xc4,0xe0,0xd8,0x6a,0x7b,0x04,0x30,0xd8,0xcd,0xb7,0x80,0x70,0xb4,0xc5,0x5a}},
    {{0x2b,0x7e,0x15,0x16,0x28,0xae,0xd2,0xa6,0xab,0xf7,0x15,0x88,0x09,0xcf,0x4f,0x3c},
     {0x6b,0xc1,0xbe,0xe2,0x2e,0x40,0x9f,0x96,0xe9,0x3d,0x7e,0x11,0x73,0x93,0x17,0x2a},
     {0x3a,0xd7,0x7b,0xb4,0x0d,0x7a,0x36,0x60,0xa8,0x9e,0xca,0xf3,0x24,0x66,0xef,0x97}},
    {{0x2b,0x7e,0x15,0x16,0x28,0xae,0xd2,0xa6,0xab,0xf7,0x15,0x88,0x09,0xcf,0x4f,0x3c},
     {0xae,0x2d,0x8a,0x57,0x1e,0x03,0xac,0x9c,0x9e,0xb7,0x6f,0xac,0x45,0xaf,0x8e,0x51},
     {0xf5,0xd3,0xd5,0x85,0x03,0xb9,0x69,0x9d,0xe7,0x85,0x89,0x5a,0x96,0xfd,0xba,0xaf}},
    {{0x2b,0x7e,0x15,0x16,0x28,0xae,0xd2,0xa6,0xab,0xf7,0x15,0x88,0x09,0xcf,0x4f,0x3c},
     {0x30,0xc8,0x1c,0x46,0xa3,0x5c,0xe4,0x11,0xe5,0xfb,0xc1,0x19,0x1a,0x0a,0x52,0xef},
     {0x43,0xb1,0xcd,0x7f,0x59,0x8e,0xce,0x23,0x88,0x1b,0x00,0xe3,0xed,0x03,0x06,0x88}},
    {{0x2b,0x7e,0x15,0x16,0x28,0xae,0xd2,0xa6,0xab,0xf7,0x15,0x88,0x09,0xcf,0x4f,0x3c},
     {0xf6,0x9f,0x24,0x45,0xdf,0x4f,0x9b,0x17,0xad,0x2b,0x41,0x7b,0xe6,0x6c,0x37,0x10},
     {0x7b,0x0c,0x78,0x5e,0x27,0xe8,0xad,0x3f,0x82,0x23,0x20,0x71,0x04,0x72,0x5d,0xd4}},
};

static uint32_t rng_state = 0x2026C0DEu;
static uint32_t xorshift(void)
{
    uint32_t x = rng_state;
    x ^= x << 13; x ^= x >> 17; x ^= x << 5;
    return rng_state = x;
}

#define RANDOM_BLOCKS 16

int main(void)
{
    UART_DIV = 8;                       /* fast UART for simulation */
    puts_("rv32i-aes-soc self-test\n");

    /* GPIO: the testbench loops OUT back to IN with the halves swapped */
    GPIO_OE = 0xFFFFFFFFu;
    GPIO_OUT = 0x1234ABCDu;
    (void)GPIO_IN; (void)GPIO_IN;       /* allow the 2-flop synchroniser to settle */
    result("gpio loopback", GPIO_IN == 0xABCD1234u && GPIO_OE == 0xFFFFFFFFu);

    /* Timer: count 200 cycles, check expiry, reload and the cycle counter */
    TIMER_CTRL = 0; TIMER_STATUS = 1;
    TIMER_LOAD = 200; TIMER_COUNT = 200;
    uint32_t t0 = TIMER_CYCLE;
    TIMER_CTRL = 1;
    while (!(TIMER_STATUS & 1)) ;
    uint32_t dt = TIMER_CYCLE - t0;
    TIMER_STATUS = 1;
    int timer_ok = (dt >= 200 && dt < 260) && !(TIMER_STATUS & 1) && TIMER_COUNT <= 200;
    TIMER_CTRL = 0;
    result("timer expiry, clear and cycle counter", timer_ok);

    /* UART receive: the testbench sends 'R' (0x52, not a bit palindrome) after the banner */
    while (!(UART_STATUS & 2)) ;
    uint32_t rx = UART_RXDATA;
    result("uart receive", rx == 'R' && !(UART_STATUS & 2));

    /* AES status semantics: start clears done and sets busy; done returns */
    AES_CTRL = 1;
    uint32_t st_run = AES_STATUS;
    while (!(AES_STATUS & 1)) ;
    AES_CTRL = 1;
    uint32_t st_run2 = AES_STATUS;
    while (!(AES_STATUS & 1)) ;
    result("aes status: start clears done, sets busy", st_run == 2 && st_run2 == 2 && AES_STATUS == 1);

    /* AES known-answer tests on the accelerator */
    uint8_t out[16];
    int kat_ok = 1;
    for (int v = 0; v < 5; v++) { aes_hw(KAT[v][0], KAT[v][1], out); kat_ok &= eq16(out, KAT[v][2]); }
    result("aes hw: FIPS-197 C.1 + SP 800-38A ECB (5 vectors)", kat_ok);

    /* Software AES must agree on the same vectors */
    kat_ok = 1;
    for (int v = 0; v < 5; v++) { aes128_encrypt_sw(KAT[v][0], KAT[v][1], out); kat_ok &= eq16(out, KAT[v][2]); }
    result("aes sw: same 5 vectors", kat_ok);

    /* Random blocks: hardware vs software, with cycle counts */
    uint8_t key[16], pt[16], hw[16], sw[16];
    uint32_t cyc_hw = 0, cyc_sw = 0, t;
    int agree = 1;
    for (int b = 0; b < RANDOM_BLOCKS; b++) {
        for (int i = 0; i < 16; i += 4) {
            uint32_t r1 = xorshift(), r2 = xorshift();
            key[i] = (uint8_t)r1; key[i + 1] = (uint8_t)(r1 >> 8); key[i + 2] = (uint8_t)(r1 >> 16); key[i + 3] = (uint8_t)(r1 >> 24);
            pt[i]  = (uint8_t)r2; pt[i + 1]  = (uint8_t)(r2 >> 8); pt[i + 2]  = (uint8_t)(r2 >> 16); pt[i + 3]  = (uint8_t)(r2 >> 24);
        }
        t = TIMER_CYCLE; aes_hw(key, pt, hw);            cyc_hw += TIMER_CYCLE - t;
        t = TIMER_CYCLE; aes128_encrypt_sw(key, pt, sw); cyc_sw += TIMER_CYCLE - t;
        agree &= eq16(hw, sw);
    }
    result("aes hw == sw on 16 random key/plaintext pairs", agree);

    puts_("cycles/block  hw=");  putdec(cyc_hw / RANDOM_BLOCKS);
    puts_("  sw=");              putdec(cyc_sw / RANDOM_BLOCKS);
    puts_("\nlast ciphertext ");
    for (int i = 0; i < 16; i++) puthex(hw[i], 2);
    putc_('\n');

    puts_("ALL TESTS PASSED\n");
    while (!(UART_STATUS & 1)) ;
    GPIO_OUT = 0x600D0000u | (uint32_t)tests_run;
    for (;;) ;
}
