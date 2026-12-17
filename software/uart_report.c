#include "uart_report.h"
#include "xil_printf.h"

#define UART_LINE_MAX 120u

static unsigned uart_col;

static void out_char(char c) {
    if (uart_col >= UART_LINE_MAX) {
        xil_printf("\r\n");
        uart_col = 0;
    }
    xil_printf("%c", c);
    uart_col++;
}

static void out_str(const char *s) {
    while (*s) {
        out_char(*s++);
    }
}

static void out_nl(void) {
    xil_printf("\r\n");
    uart_col = 0;
}

static void out_hex_byte(uint8_t b) {
    static const char hex[] = "0123456789abcdef";
    out_char(hex[b >> 4]);
    out_char(hex[b & 0x0Fu]);
}

static void out_hex32(uint32_t v) {
    static const char hex[] = "0123456789abcdef";
    int shift;
    for (shift = 28; shift >= 0; shift -= 4) {
        out_char(hex[(v >> (unsigned)shift) & 0x0Fu]);
    }
}

static void out_sha(const uint8_t sha[32]) {
    unsigned i;
    for (i = 0; i < 32; i++) {
        out_hex_byte(sha[i]);
    }
}

void uart_report_file(const char *name, const uint8_t *data, uint32_t size,
                      uint32_t crc, const uint8_t sha[32], int match,
                      int show_body, uint32_t body_limit) {
    uint32_t shown = 0;
    uint32_t i;

    uart_col = 0;
    out_str("[FILE] begin name=");
    out_str(name);
    out_str(" size=");
    xil_printf("%u", (unsigned)size);
    out_nl();

    out_str("[FILE] crc32=");
    out_hex32(crc);
    out_str(" sha256=");
    out_sha(sha);
    out_nl();

    if (show_body) {
        shown = size < body_limit ? size : body_limit;
        out_str("[FILE] ---- BEGIN BODY ----");
        out_nl();
        uart_col = 0;
        for (i = 0; i < shown; i++) {
            uint8_t b = data[i];
            if (b == '\r' && i + 1u < shown && data[i + 1u] == '\n') {
                out_nl();
                i++;
            } else if (b == '\n') {
                out_nl();
            } else if (b >= 0x20u && b <= 0x7Eu) {
                out_char((char)b);
            } else {
                out_str("\\x");
                out_hex_byte(b);
            }
        }
        if (uart_col != 0) {
            out_nl();
        }
        out_str("[FILE] ---- END BODY ----");
        out_nl();
        out_str("[FILE] body shown=");
        xil_printf("%u", (unsigned)shown);
        out_str(" of ");
        xil_printf("%u", (unsigned)size);
        out_str(" bytes");
        out_nl();
        if (shown < size) {
            out_str("[FILE] body omitted: first ");
            xil_printf("%u", (unsigned)shown);
            out_str(" of ");
            xil_printf("%u", (unsigned)size);
            out_str(" bytes shown");
            out_nl();
        }
    } else {
        out_str("[FILE] body omitted");
        out_nl();
    }

    out_str("[FILE] verify size=");
    xil_printf("%u", (unsigned)size);
    out_str(" crc32=");
    out_hex32(crc);
    out_str(" sha256=");
    out_sha(sha);
    out_str(" result=");
    out_str(match ? "MATCH" : "MISMATCH");
    out_nl();
}
