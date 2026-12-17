#include <stdint.h>
#include <stdio.h>
#include <string.h>
enum { BLOCK_BYTES = 512, HEADER_BYTES = 32, PAYLOAD_BYTES = 16 };
static const uint8_t magic[8] = {'W','S','M','E','N','V','0','1'};
static const uint8_t payload[16] = {'S','E','N','S','-','Q','6','B','-','P','A','Y','L','O','A','D'};
static uint32_t get32(const uint8_t *p) {
    return (uint32_t)p[0] | ((uint32_t)p[1]<<8) | ((uint32_t)p[2]<<16) | ((uint32_t)p[3]<<24);
}
static uint64_t get64(const uint8_t *p) {
    uint64_t v=0; for (unsigned i=0;i<8;i++) v |= (uint64_t)p[i] << (8*i); return v;
}
static void put32(uint8_t *p, uint32_t v) {
    for (unsigned i=0;i<4;i++) p[i]=(uint8_t)(v>>(8*i));
}
static uint32_t fnv(const uint8_t *p, uint32_t n) {
    uint32_t h=UINT32_C(0x811c9dc5);
    for (uint32_t i=0;i<n;i++) { h ^= p[i]; h *= UINT32_C(0x01000193); }
    return h;
}
static int valid(const uint8_t b[BLOCK_BYTES]) {
    if (memcmp(b,magic,8)!=0 || get32(b+8)!=1 || get32(b+12)!=HEADER_BYTES) return 0;
    uint32_t n=get32(b+16);
    if (n!=PAYLOAD_BYTES || n>BLOCK_BYTES-HEADER_BYTES || get64(b+24)!=0) return 0;
    return get32(b+20)==fnv(b+HEADER_BYTES,n);
}
static void make_valid(uint8_t b[BLOCK_BYTES]) {
    memset(b,0,BLOCK_BYTES); memcpy(b,magic,8);
    put32(b+8,1); put32(b+12,HEADER_BYTES); put32(b+16,PAYLOAD_BYTES);
    memcpy(b+HEADER_BYTES,payload,PAYLOAD_BYTES);
    put32(b+20,fnv(b+HEADER_BYTES,PAYLOAD_BYTES));
}
int main(void) {
    uint8_t b[BLOCK_BYTES], t[BLOCK_BYTES]; unsigned rejected=0;
    make_valid(b); if (!valid(b)) return 1;
    memcpy(t,b,sizeof t); t[0]^=1; rejected += !valid(t);
    memcpy(t,b,sizeof t); put32(t+8,2); rejected += !valid(t);
    memcpy(t,b,sizeof t); put32(t+12,31); rejected += !valid(t);
    memcpy(t,b,sizeof t); put32(t+16,481); rejected += !valid(t);
    memcpy(t,b,sizeof t); t[20]^=1; rejected += !valid(t);
    memcpy(t,b,sizeof t); t[HEADER_BYTES]^=1; rejected += !valid(t);
    uint32_t checksum=get32(b+20);
    if (rejected!=6 || checksum!=UINT32_C(0x65744427)) return 2;
    printf("envelope=pass negatives=%u checksum=%08lx\n",rejected,(unsigned long)checksum);
    return 0;
}
