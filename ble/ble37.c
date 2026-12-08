/* Single-channel LE 1M lab tool for the ble37xA9 FPGA image. */
#define _POSIX_C_SOURCE 200809L
#include <libbladeRF.h>
#include <errno.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

enum { BUFFER_WORDS = 2048 };

static int receive(struct bladerf *dev)
{
    uint32_t words[BUFFER_WORDS];
    struct bladerf_metadata meta = {0};
    int status = bladerf_sync_rx(dev, words, BUFFER_WORDS, &meta, 5000);
    if (status != 0)
        return status;

    if (meta.actual_count < 3)
        return BLADERF_ERR_INVAL;
    unsigned size = words[0] & 0xff;
    if (words[0] >> 8 != 0x424c25 ||
        size < 8 || size > 39 || meta.actual_count != 1 + (size + 3) / 4 ||
        ((words[1] >> 8) & 0xff) + 2 != size) {
        fprintf(stderr, "Unexpected packet format. Load the ble37xA9 image.\n");
        return BLADERF_ERR_INVAL;
    }
    printf("ch37 pdu=");
    for (unsigned i = 0; i < size; i++)
        printf("%02x", (unsigned)((words[1 + i / 4] >> (8 * (i % 4))) & 0xff));
    puts("");
    fflush(stdout);
    return 0;
}

static int beacon(struct bladerf *dev)
{
    /* SC16_Q11 little-endian I/Q pairs. Ahead of the waveform, one token
       requests the FPGA beacon. The rest of this TX block is silence. */
    static const int16_t trigger[2 * BUFFER_WORDS] = {[128] = 55, [129] = 177};
    int status = bladerf_sync_tx(dev, trigger, BUFFER_WORDS, NULL, 1000);
    /* USB submission is asynchronous. Space successive beacons and allow the
       final transfer to complete before disabling TX. */
    struct timespec delay = {.tv_nsec = 105000000};
    while (nanosleep(&delay, &delay) < 0 && errno == EINTR) {}
    return status;
}

int main(int argc, char **argv)
{
    if (argc != 4 || (strcmp(argv[2], "rx") && strcmp(argv[2], "beacon"))) {
        fprintf(stderr, "Usage: %s DEVICE {rx|beacon} COUNT\n", argv[0]);
        return 2;
    }
    char *end;
    errno = 0;
    long count = strtol(argv[3], &end, 10);
    if (errno || *end || count < 1) {
        fprintf(stderr, "COUNT must be a positive integer.\n");
        return 2;
    }

    struct bladerf *dev = NULL;
    bool tx = strcmp(argv[2], "beacon") == 0;
    bladerf_channel channel = tx ? BLADERF_CHANNEL_TX(0) : BLADERF_CHANNEL_RX(0);
    bool enabled = false;
    int status;
#define CHECK(call) do { status = (call); if (status != 0) { \
    fprintf(stderr, "%s: %s\n", #call, bladerf_strerror(status)); goto done; } } while (0)

    CHECK(bladerf_open(&dev, argv[1]));
    CHECK(bladerf_set_frequency(dev, channel, 2402000000ULL));
    CHECK(bladerf_set_sample_rate(dev, channel, 4000000, NULL));
    CHECK(bladerf_set_bandwidth(dev, channel, 2000000, NULL));
    if (tx) {
        CHECK(bladerf_set_gain(dev, channel, 45));
    } else {
        CHECK(bladerf_set_gain_mode(dev, channel, BLADERF_GAIN_FASTATTACK_AGC));
    }
    CHECK(bladerf_sync_config(dev, tx ? BLADERF_TX_X1 : BLADERF_RX_X1,
                              tx ? BLADERF_FORMAT_SC16_Q11 : BLADERF_FORMAT_PACKET_META,
                              16, BUFFER_WORDS, 8, 5000));
    CHECK(bladerf_enable_module(dev, channel, true));
    enabled = true;
    for (long i = 0; i < count; i++)
        CHECK(tx ? beacon(dev) : receive(dev));

done:
    if (enabled) {
        int cleanup = bladerf_enable_module(dev, channel, false);
        if (cleanup != 0) {
            fprintf(stderr, "disable: %s\n", bladerf_strerror(cleanup));
            if (status == 0) status = cleanup;
        }
    }
    if (dev) bladerf_close(dev);
    return status == 0 ? 0 : 1;
}
