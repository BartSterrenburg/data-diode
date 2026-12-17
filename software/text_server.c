#include "text_server.h"
#include "fpga.h"
#include "lwip/tcp.h"
#include <string.h>

#define TEXT_PORT 5004
/* Longest message, newline included. */
#define TEXT_MAX 1024u

static struct {
    struct tcp_pcb *pcb;
    uint8_t line[TEXT_MAX];
    unsigned len;
    int overflow;
} t;

static uint32_t forwarded, too_long, dropped;

/* A message is every byte up to and including the newline. An overlong line is
 * dropped whole, and the byte after its newline starts the next message. */
static void feed(const uint8_t *data, unsigned n) {
    unsigned i;
    for (i = 0; i < n; i++) {
        uint8_t ch = data[i];
        if (t.overflow) {
            if (ch == '\n') {
                t.overflow = 0;
                too_long++;
            }
            continue;
        }
        if (t.len == TEXT_MAX) {
            t.len = 0;
            if (ch == '\n') {
                too_long++;
            } else {
                t.overflow = 1;
            }
            continue;
        }
        t.line[t.len++] = ch;
        if (ch == '\n') {
            if (fpga_send_text(t.line, t.len) == 0) {
                forwarded++;
            } else {
                dropped++;
            }
            t.len = 0;
        }
    }
}

static void forget(void) {
    memset(&t, 0, sizeof t);
}

static void lost(void *arg, err_t err) {
    (void)arg;
    (void)err;
    forget();
}

static err_t received(void *arg, struct tcp_pcb *pcb, struct pbuf *p, err_t err) {
    struct pbuf *q;
    (void)arg;
    if (!p) {
        tcp_recv(pcb, NULL);
        tcp_err(pcb, NULL);
        forget();
        if (tcp_close(pcb) != ERR_OK) {
            tcp_abort(pcb);
            return ERR_ABRT;
        }
        return ERR_OK;
    }
    if (err != ERR_OK) {
        pbuf_free(p);
        return err;
    }
    /* fpga_send_text waits for the previous datagram, so a busy sender slows
     * this loop and the TCP window stays closed until the bytes are handled. */
    for (q = p; q; q = q->next) {
        feed((const uint8_t *)q->payload, q->len);
    }
    tcp_recved(pcb, p->tot_len);
    pbuf_free(p);
    return ERR_OK;
}

static err_t accepted(void *arg, struct tcp_pcb *pcb, err_t err) {
    (void)arg;
    if (err != ERR_OK) {
        return err;
    }
    if (t.pcb) {
        tcp_abort(pcb);
        return ERR_ABRT;
    }
    forget();
    t.pcb = pcb;
    tcp_recv(pcb, received);
    tcp_err(pcb, lost);
    return ERR_OK;
}

int text_server_start(void) {
    struct tcp_pcb *p = tcp_new_ip_type(IPADDR_TYPE_V4);
    struct tcp_pcb *listener;
    if (!p) {
        return -1;
    }
    if (tcp_bind(p, IP_ANY_TYPE, TEXT_PORT) != ERR_OK) {
        tcp_close(p);
        return -2;
    }
    listener = tcp_listen(p);
    if (!listener) {
        tcp_close(p);
        return -3;
    }
    tcp_accept(listener, accepted);
    return 0;
}

void text_server_counts(uint32_t *sent, uint32_t *rejected, uint32_t *lost_count) {
    *sent = forwarded;
    *rejected = too_long;
    *lost_count = dropped;
}
