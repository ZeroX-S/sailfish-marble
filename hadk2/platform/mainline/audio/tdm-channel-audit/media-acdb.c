// Offline only. Query the archived ukee_mtp files through the V9 ACDB API.
// No PAL, AGM session, sound device or running ADSP is involved.
#include <acdb.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static void require(int ok, const char *what)
{
    if (!ok) {
        fprintf(stderr, "Invalid or missing %s\n", what);
        exit(1);
    }
}

static void *allocate(size_t n)
{
    require(n && n <= 32 * 1024 * 1024, "buffer length");
    void *p = calloc(1, n);
    require(p != NULL, "memory");
    return p;
}

static void dump(const char *name, const void *buf, size_t n)
{
    const uint8_t *p = buf;
    printf("%s %zu ", name, n);
    for (size_t i = 0; i < n; ++i)
        printf("%02x", p[i]);
    putchar('\n');
}

#define QUERY(verb, q, r) acdb_ioctl(ACDB_CMD_##verb, &(q), sizeof(q), &(r), sizeof(r))

static void blob(uint32_t cmd, void *req, size_t len, const char *name)
{
    AcdbBlob b = {0};
    int ret = acdb_ioctl(cmd, req, len, &b, sizeof(b));
    require(!ret, name);
    if (b.buf_size) {
        size_t n = b.buf_size;
        b.buf = allocate(n);
        require(!acdb_ioctl(cmd, req, len, &b, sizeof(b)) && b.buf_size == n, name);
    }
    dump(name, b.buf, b.buf_size);
    free(b.buf);
}

static void route(AcdbGraphKeyVector gkv, int full)
{
    AcdbGetGraphRsp graph = {0};
    require(!QUERY(GET_GRAPH, gkv, graph) && graph.num_subgraphs, "graph");
    size_t size = graph.size;
    graph.subgraphs = allocate(size);
    require(!QUERY(GET_GRAPH, gkv, graph) && graph.size == size, "graph data");
    dump("graph", graph.subgraphs, graph.size);
    uint32_t ids[128];
    uint32_t n = graph.num_subgraphs;
    require(n <= sizeof(ids) / sizeof(*ids), "subgraph count");
    const uint8_t *p = (const void *)graph.subgraphs;
    for (uint32_t i = 0; i < n; ++i) {
        AcdbSubgraph sg;
        require(size >= sizeof(sg), "subgraph header");
        memcpy(&sg, p, sizeof(sg));
        require(sg.num_dst_sgids <= (size - sizeof(sg)) / 4, "SG peers");
        size_t bytes = sizeof(sg) + sg.num_dst_sgids * 4;
        ids[i] = sg.sg_id;
        size -= bytes;
        p += bytes;
    }
    require(!size, "subgraph boundary");
    AcdbSubGraphList list = {n, graph.subgraphs};
    if (n > 1)
        blob(ACDB_CMD_GET_SUBGRAPH_CONNECTIONS, &list, sizeof(list), "links");
    if (full) {
        AcdbSgIdGraphKeyVector req = {n, ids, gkv};
        AcdbGetSubgraphDataRsp data = {0};
        require(!QUERY(GET_SUBGRAPH_DATA, req, data), "data size");
        size_t len = data.spf_blob.buf_size;
        data.spf_blob.buf = allocate(len);
        data.driver_prop.sub_graph_prop_data = allocate(data.driver_prop.size);
        require(!QUERY(GET_SUBGRAPH_DATA, req, data) && data.spf_blob.buf_size == len, "SPF");
        dump("spf", data.spf_blob.buf, len);
        free(data.spf_blob.buf);
        free(data.driver_prop.sub_graph_prop_data);
        AcdbSgIdCalKeyVector cal = {.num_sg_ids=n, .sg_ids=ids};
        blob(ACDB_CMD_GET_SUBGRAPH_CALIBRATION_DATA_NONPERSIST, &cal, sizeof(cal), "default-cal");
        if (full == 2) {
            free(graph.subgraphs);
            return;
        }
        const struct { uint32_t id, key, value; const char *name; } tags[] = {
            {0xc0000004, 0xa9000000, 2, "tdm2"},
            {0xc0000004, 0xa9000000, 3, "tdm3"},
            {0xc0000040, 0xe0000000, 3, "mask3"},
            {0xc0000040, 0xe0000000, 7, "mask7"}
        };
        for (size_t i = 0; i < sizeof(tags) / sizeof(*tags); ++i) {
            AcdbKeyValuePair key = {tags[i].key, tags[i].value};
            AcdbSgIdModuleTag tag = {n, ids, {tags[i].id, {1, &key}}};
            blob(ACDB_CMD_GET_MODULE_TAG_DATA, &tag, sizeof(tag), tags[i].name);
        }
    }
    free(graph.subgraphs);
}

static void inventory(void)
{
    AcdbUintList subset = {0};
    AcdbKeyVectorList keys = {0};
    require(!QUERY(GET_SUPPORTED_GKVS, subset, keys), "GKV count");
    size_t len = keys.list_size;
    keys.key_vector_list = allocate(len);
    require(!QUERY(GET_SUPPORTED_GKVS, subset, keys) && keys.list_size == len, "GKV list");
    const uint8_t *p = (const void *)keys.key_vector_list;
    printf("supported %u\n", keys.num_key_vectors);
    for (uint32_t k = 0; k < keys.num_key_vectors; ++k) {
        uint32_t n;
        require(len >= sizeof(n), "key vector header");
        memcpy(&n, p, sizeof(n));
        p += sizeof(n);
        len -= sizeof(n);
        AcdbKeyValuePair kv[64];
        require(n && n <= 64 && n <= len / sizeof(kv[0]), "key vector bounds");
        size_t bytes = n * sizeof(kv[0]);
        memcpy(kv, p, bytes);
        p += bytes;
        len -= bytes;
        dump("vector", kv, bytes);
        route((AcdbGraphKeyVector){n, kv}, 0);
    }
    require(!len, "GKV list boundary");
    free(keys.key_vector_list);
}

int main(int argc, char **argv)
{
    require(argc == 3, "arguments (Forte.acdb workspace.qwsp)");
    AcdbDataFiles files = {.num_files = 2};
    for (unsigned i = 0; i < 2; ++i) {
        size_t len = strlen(argv[i+1]);
        require(len < sizeof(files.acdbFiles[i].fileName), "V9 path");
        files.acdbFiles[i].fileNameLen = len;
        memcpy(files.acdbFiles[i].fileName, argv[i+1], len + 1);
    }
    require(!acdb_init(&files, NULL), "ACDB init");
    for (unsigned instance = 1; instance <= 2; ++instance) {
        AcdbKeyValuePair kv[] = {{0xa1000000, 0xa1000001}, {0xab000000, instance},
                                 {0xa2000000, 0xa2000001}, {0xac000000, 0xac000002}};
        dump("media", kv, sizeof(kv));
        route((AcdbGraphKeyVector){4, kv}, 1);
    }
    AcdbKeyValuePair vi = {0xa3000000, 0xa3000009};
    dump("vi", &vi, sizeof(vi));
    route((AcdbGraphKeyVector){1, &vi}, 2);
    inventory();
    require(!acdb_deinit() && !ferror(stdout), "ACDB deinit or output");
    return 0;
}
