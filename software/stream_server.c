#include "stream_server.h"
#include "fpga.h"
#include "lwip/tcp.h"
#include <string.h>

#define STREAM_PORT 5005
/* Five MPEG-TS packets of 188 bytes, so a lost datagram never splits one. */
#define BLOCK 940u

static struct {
    struct tcp_pcb *pcb;
    uint8_t block[BLOCK];
    unsigned len;
} s;

static uint32_t forwarded, dropped;

static void flush(void) {
    if (s.len == 0) {
        return;
    }
    if (fpga_send_text(s.block, s.len) == 0) {
        forwarded++;
    } else {
        dropped++;
    }
    s.len = 0;
}

static void feed(const uint8_t *data, unsigned n) {
    while (n) {
        unsigned take = BLOCK - s.len;
        if (take > n) {
            take = n;
        }
        memcpy(s.block + s.len, data, take);
        s.len += take;
        data += take;
        n -= take;
        if (s.len == BLOCK) {
            flush();
        }
    }
}

static void lost(void *arg, err_t err) {
    (void)arg;
    (void)err;
    memset(&s, 0, sizeof s);
}

static err_t received(void *arg, struct tcp_pcb *pcb, struct pbuf *p, err_t err) {
    struct pbuf *q;
    (void)arg;
    if (!p) {
        tcp_recv(pcb, NULL);
        tcp_err(pcb, NULL);
        /* The tail of the stream is shorter than a block and still has to leave. */
        flush();
        memset(&s, 0, sizeof s);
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
    if (s.pcb) {
        tcp_abort(pcb);
        return ERR_ABRT;
    }
    memset(&s, 0, sizeof s);
    s.pcb = pcb;
    tcp_recv(pcb, received);
    tcp_err(pcb, lost);
    return ERR_OK;
}

int stream_server_start(void) {
    struct tcp_pcb *p = tcp_new_ip_type(IPADDR_TYPE_V4);
    struct tcp_pcb *listener;
    if (!p) {
        return -1;
    }
    if (tcp_bind(p, IP_ANY_TYPE, STREAM_PORT) != ERR_OK) {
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

void stream_server_counts(uint32_t *sent, uint32_t *lost_count) {
    *sent = forwarded;
    *lost_count = dropped;
}
