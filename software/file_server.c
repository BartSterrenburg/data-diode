#include "file_server.h"
#include "file_hash.h"
#include "uart_report.h"
#include "lwip/tcp.h"
#include "lwip/pbuf.h"
#include <stdio.h>
#include <string.h>

#define FS_PORT 5003
#define FS_MAX_BYTES (2u * 1024u * 1024u)
#define FS_NAME_MAX 64u
#define FS_HDR_FIXED 54u
#define FS_BODY_LIMIT 4096u
#define FS_TIMEOUT_POLLS 20u

typedef enum {
    FS_IDLE,
    FS_HEADER,
    FS_NAME,
    FS_BODY,
    FS_DONE
} fs_state_t;

static uint8_t fs_buf[FS_MAX_BYTES];

static struct {
    struct tcp_pcb *pcb;
    fs_state_t state;
    uint8_t hdr[FS_HDR_FIXED];
    uint32_t hdr_have;
    uint8_t name[FS_NAME_MAX + 1u];
    uint32_t name_have;
    uint16_t name_len;
    uint32_t file_size;
    uint32_t received;
    uint32_t chunk_size;
    uint8_t flags;
    uint8_t declared_sha[32];
    uint8_t computed_sha[32];
    file_sha256_ctx sha;
    uint32_t crc;
    uint8_t busy;
    uint8_t close_pending;
    uint16_t idle_polls;
    char pending[256];
    uint16_t pending_len;
    uint8_t pending_active;
    const char *error;
} fs;

static uint16_t be16(const uint8_t *p) {
    return (uint16_t)(((uint16_t)p[0] << 8) | p[1]);
}

static uint32_t be32(const uint8_t *p) {
    return ((uint32_t)p[0] << 24) | ((uint32_t)p[1] << 16) |
           ((uint32_t)p[2] << 8) | (uint32_t)p[3];
}

static uint64_t be64(const uint8_t *p) {
    uint64_t v = 0;
    unsigned i;
    for (i = 0; i < 8; i++) {
        v = (v << 8) | p[i];
    }
    return v;
}

static void hexcat(char *dst, const uint8_t *src, unsigned len) {
    static const char hex[] = "0123456789abcdef";
    unsigned i;
    for (i = 0; i < len; i++) {
        dst[i * 2] = hex[src[i] >> 4];
        dst[i * 2 + 1] = hex[src[i] & 0x0Fu];
    }
    dst[len * 2] = 0;
}

static void fs_reset(void) {
    memset(&fs, 0, sizeof fs);
}

static void fs_name_sanitize(void) {
    uint32_t i;
    if (fs.name_len == 0) {
        memcpy(fs.name, "file", 4);
        fs.name_len = 4;
    }
    for (i = 0; i < fs.name_len; i++) {
        uint8_t c = fs.name[i];
        int ok = (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') ||
                 (c >= '0' && c <= '9') || c == '.' || c == '-' || c == '_';
        if (!ok) {
            fs.name[i] = '_';
        }
    }
    fs.name[fs.name_len] = 0;
}

static void fs_flush(void) {
    if (!fs.pending_active) {
        return;
    }
    if (!fs.pcb) {
        fs.pending_active = 0;
        return;
    }
    if (tcp_sndbuf(fs.pcb) < fs.pending_len) {
        return;
    }
    if (tcp_write(fs.pcb, fs.pending, fs.pending_len, TCP_WRITE_FLAG_COPY) != ERR_OK) {
        return;
    }
    tcp_output(fs.pcb);
    fs.pending_active = 0;
    fs.close_pending = 1;
}

static int fs_reply(const char *s) {
    size_t len = strlen(s);
    if (len > sizeof fs.pending || fs.pending_active) {
        return -1;
    }
    if (fs.pcb && tcp_sndbuf(fs.pcb) >= (u16_t)len) {
        if (tcp_write(fs.pcb, s, (u16_t)len, TCP_WRITE_FLAG_COPY) == ERR_OK) {
            tcp_output(fs.pcb);
            fs.close_pending = 1;
            return 0;
        }
    }
    memcpy(fs.pending, s, len);
    fs.pending_len = (uint16_t)len;
    fs.pending_active = 1;
    return 0;
}

static void fs_fail(const char *reason) {
    char reply[192];
    if (!strcmp(reason, "ABORTED")) {
        snprintf(reply, sizeof reply,
                 "ERR FILE reason=ABORTED received=%u expected=%u\r\n",
                 (unsigned)fs.received, (unsigned)fs.file_size);
    } else {
        snprintf(reply, sizeof reply, "ERR FILE reason=%s\r\n", reason);
    }
    fs.state = FS_DONE;
    fs_reply(reply);
}

static void fs_complete(void) {
    char reply[256];
    char expected[65];
    char computed[65];
    uint32_t crc;
    int match;

    file_sha256_final(&fs.sha, fs.computed_sha);
    crc = file_crc32_final(fs.crc);
    match = memcmp(fs.declared_sha, fs.computed_sha, 32) == 0;

    uart_report_file((const char *)fs.name, fs_buf, fs.file_size, crc,
                     fs.computed_sha, match, (fs.flags & 1u) == 0, FS_BODY_LIMIT);

    hexcat(computed, fs.computed_sha, 32);
    if (match) {
        snprintf(reply, sizeof reply,
                 "OK FILE name=%s size=%u crc32=%08x sha256=%s\r\n",
                 (const char *)fs.name, (unsigned)fs.file_size,
                 (unsigned)crc, computed);
    } else {
        hexcat(expected, fs.declared_sha, 32);
        snprintf(reply, sizeof reply,
                 "ERR FILE reason=HASH_MISMATCH expected=%s computed=%s\r\n",
                 expected, computed);
    }
    fs.state = FS_DONE;
    fs_reply(reply);
}

static void fs_start_body(void) {
    fs_name_sanitize();
    file_sha256_init(&fs.sha);
    file_crc32_init(&fs.crc);
    fs.received = 0;
    fs.state = FS_BODY;
    if (fs.file_size == 0) {
        fs_complete();
    }
}

static int fs_parse_header(void) {
    uint16_t hlen;
    uint64_t size;

    if (memcmp(fs.hdr, "DIOF", 4) != 0) {
        fs.error = "BAD_MAGIC";
        return -1;
    }
    if (fs.hdr[4] != 1u) {
        fs.error = "BAD_VERSION";
        return -1;
    }
    fs.flags = fs.hdr[5];
    hlen = be16(fs.hdr + 6);
    fs.name_len = be16(fs.hdr + 52);
    if (fs.name_len > FS_NAME_MAX) {
        fs.error = "BAD_NAME";
        return -1;
    }
    if (hlen != FS_HDR_FIXED + fs.name_len) {
        fs.error = "BAD_HEADER";
        return -1;
    }
    size = be64(fs.hdr + 8);
    if (size > FS_MAX_BYTES) {
        fs.error = "TOO_LARGE";
        return -1;
    }
    fs.file_size = (uint32_t)size;
    fs.chunk_size = be32(fs.hdr + 16);
    if (fs.chunk_size > 1472u) {
        fs.error = "BAD_CHUNK";
        return -1;
    }
    memcpy(fs.declared_sha, fs.hdr + 20, 32);
    fs.name_have = 0;
    fs.state = fs.name_len ? FS_NAME : FS_BODY;
    if (fs.state == FS_BODY) {
        fs_start_body();
    }
    return 0;
}

static int fs_consume(const uint8_t *data, uint32_t len) {
    while (len > 0) {
        if (fs.state == FS_HEADER) {
            uint32_t n = FS_HDR_FIXED - fs.hdr_have;
            if (n > len) {
                n = len;
            }
            memcpy(fs.hdr + fs.hdr_have, data, n);
            fs.hdr_have += n;
            data += n;
            len -= n;
            if (fs.hdr_have == FS_HDR_FIXED && fs_parse_header() != 0) {
                return -1;
            }
        } else if (fs.state == FS_NAME) {
            uint32_t n = (uint32_t)fs.name_len - fs.name_have;
            if (n > len) {
                n = len;
            }
            memcpy(fs.name + fs.name_have, data, n);
            fs.name_have += n;
            data += n;
            len -= n;
            if (fs.name_have == fs.name_len) {
                fs_start_body();
            }
        } else if (fs.state == FS_BODY) {
            uint32_t room = fs.file_size - fs.received;
            uint32_t n = room < len ? room : len;
            if (n > 0) {
                memcpy(fs_buf + fs.received, data, n);
                file_sha256_update(&fs.sha, data, n);
                file_crc32_update(&fs.crc, data, n);
                fs.received += n;
                data += n;
                len -= n;
            }
            if (fs.received == fs.file_size) {
                fs_complete();
                if (len > 0) {
                    fs.error = "EXTRA_DATA";
                    return -1;
                }
            }
        } else {
            fs.error = "UNEXPECTED";
            return -1;
        }
    }
    return 0;
}

static err_t fs_recv(void *arg, struct tcp_pcb *pcb, struct pbuf *p, err_t err) {
    uint32_t consumed = 0;
    struct pbuf *q;
    (void)arg;

    fs.idle_polls = 0;
    if (!p) {
        if (fs.state != FS_DONE) {
            fs_fail("ABORTED");
        }
        return ERR_OK;
    }
    if (err != ERR_OK) {
        pbuf_free(p);
        fs_fail("RECV");
        return ERR_OK;
    }
    for (q = p; q; q = q->next) {
        if (fs_consume((const uint8_t *)q->payload, q->len) != 0) {
            pbuf_free(p);
            if (fs.state != FS_DONE) {
                fs_fail(fs.error ? fs.error : "PROTOCOL");
            }
            return ERR_OK;
        }
        consumed += q->len;
    }
    pbuf_free(p);
    if (consumed > 0) {
        tcp_recved(pcb, (u16_t)consumed);
    }
    return ERR_OK;
}

static err_t fs_sent(void *arg, struct tcp_pcb *pcb, u16_t len) {
    (void)arg;
    (void)len;
    if (fs.pending_active) {
        fs_flush();
        return ERR_OK;
    }
    if (fs.close_pending) {
        fs.busy = 0;
        fs.pcb = 0;
        tcp_recv(pcb, NULL);
        tcp_sent(pcb, NULL);
        tcp_poll(pcb, NULL, 0);
        tcp_err(pcb, NULL);
        if (tcp_close(pcb) != ERR_OK) {
            tcp_abort(pcb);
        }
        fs_reset();
    }
    return ERR_OK;
}

static err_t fs_poll(void *arg, struct tcp_pcb *pcb) {
    (void)arg;
    if (!fs.busy) {
        return ERR_OK;
    }
    if (fs.pending_active) {
        fs_flush();
    }
    if (fs.close_pending) {
        tcp_output(pcb);
    }
    if (++fs.idle_polls > FS_TIMEOUT_POLLS) {
        fs.busy = 0;
        fs.pcb = 0;
        tcp_abort(pcb);
        fs_reset();
        return ERR_ABRT;
    }
    return ERR_OK;
}

static void fs_err(void *arg, err_t err) {
    (void)arg;
    (void)err;
    fs_reset();
}

static err_t fs_accepted(void *arg, struct tcp_pcb *pcb, err_t err) {
    (void)arg;
    if (err != ERR_OK) {
        return err;
    }
    if (fs.busy) {
        tcp_abort(pcb);
        return ERR_ABRT;
    }
    fs_reset();
    fs.pcb = pcb;
    fs.busy = 1;
    fs.state = FS_HEADER;
    tcp_recv(pcb, fs_recv);
    tcp_sent(pcb, fs_sent);
    tcp_err(pcb, fs_err);
    tcp_poll(pcb, fs_poll, 2);
    tcp_nagle_disable(pcb);
    return ERR_OK;
}

int file_server_start(void) {
    struct tcp_pcb *p = tcp_new_ip_type(IPADDR_TYPE_V4);
    struct tcp_pcb *listener;
    if (!p) {
        return -1;
    }
    if (tcp_bind(p, IP_ANY_TYPE, FS_PORT) != ERR_OK) {
        tcp_close(p);
        return -2;
    }
    listener = tcp_listen(p);
    if (!listener) {
        tcp_close(p);
        return -3;
    }
    tcp_accept(listener, fs_accepted);
    return 0;
}

void file_server_poll(void) {
    fs_flush();
    if (fs.pcb && fs.close_pending) {
        tcp_output(fs.pcb);
    }
}
