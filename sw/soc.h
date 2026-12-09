/* Register map of the RV32I + AES-128 SoC (see rtl/soc_top.v). */
#pragma once
#include <stdint.h>

#define REG(addr) (*(volatile uint32_t *)(addr))

#define UART_BASE   0x10000000u
#define UART_TXDATA REG(UART_BASE + 0x00)
#define UART_RXDATA REG(UART_BASE + 0x04)
#define UART_STATUS REG(UART_BASE + 0x08)   /* bit0 tx_ready, bit1 rx_valid */
#define UART_DIV    REG(UART_BASE + 0x0C)

#define GPIO_BASE   0x10001000u
#define GPIO_OUT    REG(GPIO_BASE + 0x00)
#define GPIO_OE     REG(GPIO_BASE + 0x04)
#define GPIO_IN     REG(GPIO_BASE + 0x08)

#define TIMER_BASE   0x10002000u
#define TIMER_LOAD   REG(TIMER_BASE + 0x00)
#define TIMER_CTRL   REG(TIMER_BASE + 0x04)   /* bit0 enable, bit1 irq enable */
#define TIMER_COUNT  REG(TIMER_BASE + 0x08)
#define TIMER_STATUS REG(TIMER_BASE + 0x0C)   /* bit0 expired, write 1 to clear */
#define TIMER_CYCLE  REG(TIMER_BASE + 0x10)

#define AES_BASE    0x10003000u
#define AES_CTRL    REG(AES_BASE + 0x00)      /* bit0 start */
#define AES_STATUS  REG(AES_BASE + 0x04)      /* bit0 done, bit1 busy */
#define AES_KEY(i)  REG(AES_BASE + 0x08 + 4 * (i))
#define AES_DIN(i)  REG(AES_BASE + 0x18 + 4 * (i))
#define AES_DOUT(i) REG(AES_BASE + 0x28 + 4 * (i))
