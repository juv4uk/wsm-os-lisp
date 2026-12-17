#include <stdint.h>
#include <stdio.h>
enum { ENTRY_COUNT=256, NEGATIVE_COUNT=16 };
typedef struct { uint32_t key; uint32_t value; } Entry;
static int find_value(const Entry table[ENTRY_COUNT], uint32_t key, uint32_t *value) {
    for (unsigned i=0;i<ENTRY_COUNT;i++) if (table[i].key==key) { *value=table[i].value; return 1; }
    return 0;
}
int main(void) {
    Entry table[ENTRY_COUNT]; uint32_t checksum=0; unsigned hits=0,misses=0;
    for (unsigned i=0;i<ENTRY_COUNT;i++) { table[i].key=i*3u+1u; table[i].value=i*7u+5u; }
    for (unsigned i=0;i<ENTRY_COUNT;i++) {
        uint32_t value=0;
        if (!find_value(table,i*3u+1u,&value) || value!=i*7u+5u) return 1;
        checksum+=value; ++hits;
    }
    for (unsigned i=0;i<NEGATIVE_COUNT;i++) {
        uint32_t value=0; if (find_value(table,i*3u+2u,&value)) return 2; ++misses;
    }
    if (checksum!=UINT32_C(229760) || hits!=ENTRY_COUNT || misses!=NEGATIVE_COUNT) return 3;
    printf("table=pass hits=%u misses=%u checksum=%lu\n",hits,misses,(unsigned long)checksum);
    return 0;
}
