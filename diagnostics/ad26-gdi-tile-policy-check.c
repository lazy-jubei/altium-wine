/* Standalone policy tests. Compile with -I<patched Wine>/dlls/winemac.drv. */
#include <assert.h>
#include <stdio.h>
#include "ad26_gdi_tile_policy.h"

static void geometry(void)
{
    struct ad26_tile_geometry g;
    struct ad26_tile_piece p, prev;
    uint32_t row, col, area = 0;
    /* Reference reviewed Retina symmetric crop: 30 tiles, top-down source,
     * bottom-up host ordering, including the smaller final row. */
    assert(ad26_tile_geometry_init(&g, 5130, 2728, 5, 5, 5120, 2718, 2, true));
    assert(g.cols == 5 && g.rows == 6);
    for (row = 0; row < g.rows; row++) for (col = 0; col < g.cols; col++)
    {
        assert(ad26_tile_piece_at(&g, col, row, &p));
        assert(p.x == g.x + col * AD26_TILE_WIDTH && p.y == g.y + row * AD26_TILE_HEIGHT);
        assert(p.host_x + g.x == p.x);
        assert(p.host_y + p.height + p.y - g.y == g.height);
        assert(p.width && p.height && p.x + p.width <= g.x + g.width && p.y + p.height <= g.y + g.height);
        if (col) { assert(ad26_tile_piece_at(&g, col - 1, row, &prev)); assert(prev.x + prev.width == p.x); }
        if (row) { assert(ad26_tile_piece_at(&g, col, row - 1, &prev)); assert(prev.y + prev.height == p.y); assert(p.host_y + p.height == prev.host_y); }
        area += p.width * p.height;
    }
    assert(area == 5120u * 2718u);
    assert(ad26_tile_piece_at(&g, 0, 0, &p) && p.host_y == 2206 && p.height == 512);
    assert(ad26_tile_piece_at(&g, 4, 5, &p) && p.host_y == 0 && p.height == 158);
    assert(!ad26_tile_piece_at(&g, 5, 0, &p));
    assert(!ad26_tile_piece_at(&g, 0, 6, &p));
    assert(!ad26_tile_piece_at(&g, 0, 0, NULL));
    assert(ad26_tile_geometry_init(&g, 1173, 785, 0, 0, 1173, 785, 1, true));
    assert(ad26_tile_piece_at(&g, 1, 1, &p) && p.width == 149 && p.height == 273 && p.host_y == 0);
    assert(ad26_tile_geometry_init(&g, 8192, 8192, 0, 0, 8192, 8192, 2, true));
    assert(g.cols == 8 && g.rows == 16);
    assert(!ad26_tile_geometry_init(&g, 8193, 8192, 0, 0, 8193, 8192, 2, true));
    assert(!ad26_tile_geometry_init(&g, 5130, 2728, 4, 5, 5120, 2718, 2, true)); /* asymmetric */
    assert(!ad26_tile_geometry_init(&g, 5130, 2728, 5, 4, 5120, 2718, 2, true));
    assert(!ad26_tile_geometry_init(&g, 5130, 2728, 5, 5, 5120, 2718, 2, false)); /* unverified orientation */
    assert(!ad26_tile_geometry_init(&g, 5130, 2728, 5, 5, 5120, 2718, 3, true));
    assert(!ad26_tile_geometry_init(&g, 899, 500, 0, 0, 899, 500, 1, true));
    assert(!ad26_tile_geometry_init(&g, 900, 499, 0, 0, 900, 499, 1, true));
    assert(!ad26_tile_geometry_init(&g, 1000, 1000, UINT32_MAX, 0, 1000, 1000, 1, true));
    assert(!ad26_tile_geometry_init(NULL, 1000, 1000, 0, 0, 1000, 1000, 1, true));
}

static void gesture(void)
{
    /* Every single denied condition, and every combination, must refuse. */
    unsigned x;
    for (x = 0; x < 512; x++)
    {
        bool allowed = ad26_tile_gesture_allowed(x & 1, x & 2, x & 4, x & 8,
                x & 16, x & 32, x & 64, x & 128, x & 256);
        assert(allowed == (x == 255));
    }
}


static void set_bit(uint8_t *data,size_t stride,uint32_t x,uint32_t y)
{ data[(size_t)y*stride+x/8] |= (uint8_t)(0x80u>>(x%8)); }
static void clear_bit(uint8_t *data,size_t stride,uint32_t x,uint32_t y)
{ data[(size_t)y*stride+x/8] &= (uint8_t)~(0x80u>>(x%8)); }
static void mask(void)
{
    const uint32_t w=13,h=7;const size_t stride=4;
    uint8_t data[28]={0};struct ad26_shape_rect r;
    assert(!ad26_shape_exact_rectangle(data,sizeof(data),w,h,stride,&r));
    for(uint32_t y=1;y<4;y++)for(uint32_t x=2;x<10;x++)set_bit(data,stride,x,y);
    /* Unused low bits in the last visible byte and padding rows do not
     * manufacture visible shape pixels or create false mismatches. */
    data[stride+1]|=3;data[2*stride+2]=0xff;data[3*stride+3]=0x55;
    assert(ad26_shape_exact_rectangle(data,sizeof(data),w,h,stride,&r));
    assert(r.x==2&&r.y==1&&r.width==8&&r.height==3);
    clear_bit(data,stride,5,2);assert(!ad26_shape_exact_rectangle(data,sizeof(data),w,h,stride,&r));
    set_bit(data,stride,5,2);set_bit(data,stride,11,1);assert(!ad26_shape_exact_rectangle(data,sizeof(data),w,h,stride,&r));
    clear_bit(data,stride,11,1);set_bit(data,stride,2,5);assert(!ad26_shape_exact_rectangle(data,sizeof(data),w,h,stride,&r));
    clear_bit(data,stride,2,5);
    for(uint32_t x=2;x<10;x++)clear_bit(data,stride,x,2);
    assert(!ad26_shape_exact_rectangle(data,sizeof(data),w,h,stride,&r));
    for(uint32_t y=0;y<h;y++)for(uint32_t x=0;x<w;x++)set_bit(data,stride,x,y);
    assert(ad26_shape_exact_rectangle(data,sizeof(data),w,h,stride,&r));
    assert(r.x==0&&r.y==0&&r.width==w&&r.height==h);
    assert(!ad26_shape_exact_rectangle(data,sizeof(data)-1,w,h,stride,&r));
    assert(!ad26_shape_exact_rectangle(data,sizeof(data),w,h,1,&r));
    assert(!ad26_shape_exact_rectangle(data,sizeof(data),UINT32_MAX,h,stride,&r));
    assert(!ad26_shape_exact_rectangle(NULL,sizeof(data),w,h,stride,&r));
}

int main(void)
{
    geometry(); gesture(); mask();
    puts("PASS: exact mirrored crop/row ordering, complete tile coverage, edges, bounds, 512 gesture conditions, exact mask rectangle and malformed/hole/disjoint rejection");
    return 0;
}
