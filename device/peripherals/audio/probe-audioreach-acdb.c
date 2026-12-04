#include <errno.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include <acdb.h>

static int parse_entry(const char *text, AcdbKeyValuePair *entry)
{
    char *end;
    errno = 0;
    unsigned long key = strtoul(text, &end, 0);
    if (errno || end == text || *end != '=' || key > UINT32_MAX)
        return -1;

    const char *value_text = end + 1;
    unsigned long value = strtoul(value_text, &end, 0);
    if (errno || end == value_text || *end != '\0' || value > UINT32_MAX)
        return -1;

    entry->key = (uint32_t)key;
    entry->value = (uint32_t)value;
    return 0;
}

static int read_graph(AcdbGraphKeyVector *vector, const char *route)
{
    AcdbGetGraphRsp graph = { 0 };
    int32_t status = acdb_ioctl(ACDB_CMD_GET_GRAPH, vector, sizeof(*vector), &graph, sizeof(graph));
    if (status != 0 || graph.num_subgraphs == 0 || graph.size == 0) {
        fprintf(stderr, "ACDB graph lookup failed for %s: status=%d, subgraphs=%u, bytes=%u\n",
                route, status, graph.num_subgraphs, graph.size);
        return 1;
    }

    graph.subgraphs = malloc(graph.size);
    if (!graph.subgraphs)
        return 1;
    status = acdb_ioctl(ACDB_CMD_GET_GRAPH, vector, sizeof(*vector), &graph, sizeof(graph));
    free(graph.subgraphs);
    if (status != 0) {
        fprintf(stderr, "ACDB graph read failed for %s: %d\n", route, status);
        return 1;
    }
    printf("marble_acdb_graph=ready|route=%s|subgraphs=%u|bytes=%u\n",
           route, graph.num_subgraphs, graph.size);
    return 0;
}

int main(int argc, char **argv)
{
    if (argc < 5) {
        fprintf(stderr, "Usage: %s CAL.acdb WORKSPACE.qwsp ROUTE KEY=VALUE [...]\n", argv[0]);
        return 2;
    }

    AcdbDataFiles files = { .num_files = 2 };
    for (uint32_t i = 0; i < files.num_files; ++i) {
        size_t length = strlen(argv[i + 1]);
        if (length >= sizeof(files.acdbFiles[i].fileName)) {
            fputs("Calibration file path is too long\n", stderr);
            return 2;
        }
        files.acdbFiles[i].fileNameLen = (uint32_t)length;
        memcpy(files.acdbFiles[i].fileName, argv[i + 1], length + 1);
    }

    AcdbKeyValuePair *entries = calloc((size_t)(argc - 4), sizeof(*entries));
    if (!entries)
        return 1;
    AcdbGraphKeyVector vector = { .num_keys = (uint32_t)(argc - 4), .graph_key_vector = entries };
    for (uint32_t i = 0; i < vector.num_keys; ++i) {
        if (parse_entry(argv[i + 4], &entries[i])) {
            fprintf(stderr, "Invalid graph key/value pair: %s\n", argv[i + 4]);
            free(entries);
            return 2;
        }
    }

    int32_t status = acdb_init(&files, NULL);
    if (status != 0) {
        fprintf(stderr, "ACDB initialization failed: %d\n", status);
        free(entries);
        return 1;
    }

    int result = read_graph(&vector, argv[3]);
    free(entries);
    return (acdb_deinit() != 0 || result != 0) ? 1 : 0;
}
