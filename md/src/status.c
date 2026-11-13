// The status bar (character rows 0-4), as Godot's status_bar.gd keeps it: the game's own
// screen codes and colours from the level's memory image, updated by ports of the C64
// routines: energy meters and portraits ($C0FE, level 1), score counter ($1731), ammo /
// power counters ($B5B4), the meter under the eyes ($C239), the eyes' and lamps' colour
// cycles ($C211 / $C267) and messages in the eyes box ($A1BC). display.c draws the cells
// that differ from the captured picture.
#include "status.h"
#include "level.h"
#include "player.h"

u8 status_code[STATUS_CELLS], status_colour[STATUS_CELLS];
u8 status_dirty[STATUS_CELLS];
u16 status_list[STATUS_CELLS], status_count;

#define SCREEN 0x0400
#define COLOURS 0x04C8

static u16 routine, messages;
static u8 shown_energy[2], portrait[2];
static u32 shown_score;
static s16 meter = -1;
static u16 clock, message_time;
static u8 message_count, message;

static const u8 SIGNATURE[] = {0xB5, 0x0E, 0xD5, 0x14, 0xF0, 0x5D};   // the energy routine (+2)
static const s16 MSG_SIG[] = {0xBD, -1, -1, 0x85, 0x2D, 0xA0, 0x00, 0xA5, 0x2D, 0x99, 0x10, 0xD8};

// (in the memory image as loaded, straight from the cartridge: quick)
static u16 find(const s16 *pat, u16 n)
{
    const u8 *m = level_image();
    for (u32 a = 0; a + n < 0x10000; a++)
    {
        if (m[a] != pat[0])
            continue;
        u16 k;
        for (k = 1; k < n; k++)
            if (pat[k] >= 0 && m[a + k] != pat[k])
                break;
        if (k == n)
            return a;
    }
    return 0;
}

static u16 table(u16 offset) { return mem_word(routine + offset + 1); }

static void put(u16 cell, u8 code, s16 colour)
{
    if (cell >= STATUS_CELLS)
        return;
    bool changed = status_code[cell] != code;
    status_code[cell] = code;
    if (colour >= 0 && status_colour[cell] != colour)
    {
        status_colour[cell] = colour;
        changed = TRUE;
    }
    if (changed && !status_dirty[cell])
    {
        status_dirty[cell] = 1;
        status_list[status_count++] = cell;
    }
}

static void colour(u16 cell, u8 c) { put(cell, status_code[cell], c); }

void status_init(void)
{
    for (u16 i = 0; i < STATUS_CELLS; i++)
    {
        status_code[i] = mem_byte(SCREEN + i);
        status_colour[i] = mem_byte(COLOURS + i);
    }
    s16 sig[6];
    for (u16 k = 0; k < 6; k++)
        sig[k] = SIGNATURE[k];
    routine = find(sig, 6) - 2;
    u16 m = find(MSG_SIG, 12);
    messages = mem_word(m + 1);
    shown_energy[0] = player.energy[0];
    shown_energy[1] = player.energy[1];
    // the portraits' own characters and colours, kept to put back after a flash
    for (u16 x = 0; x < 2; x++)
    {
        u16 cells = table(x ? 0xEE : 0xB0), chars = table(x ? 0x104 : 0xC6), cols = table(x ? 0x10A : 0xCC);
        for (u16 i = 0; i < 0x1C; i++)
        {
            u8 cell = mem_byte(cells + i);
            mem_put(chars + i, status_code[cell]);
            mem_put(cols + i, status_colour[cell]);
        }
    }
}

void status_message(u8 which, u8 count)
{
    message = which;
    message_count = count;
}

static void draw_portrait(u16 x, bool flash)
{
    u16 cells = table(x ? 0xEE : 0xB0);
    for (s16 i = 0x1B; i >= 0; i--)
    {
        u8 cell = mem_byte(cells + i);
        if (flash)
            put(cell, mem_byte(table(x ? 0xF1 : 0xB3) + i), x ? 0x0D : 0x0E);
        else
            put(cell, mem_byte(table(x ? 0x104 : 0xC6) + i), mem_byte(table(x ? 0x10A : 0xCC) + i));
    }
}

// $C0FE: each meter moves 4 towards the energy, one cell redrawn per frame; the portrait
// of a character that can be swapped to flashes
static void energy(void)
{
    for (s16 x = 1; x >= 0; x--)
    {
        s16 e = player.energy[x], s = shown_energy[x];
        if (e != s)
        {
            bool rising = e > s;
            s16 v;
            if (rising)
            {
                s = s + 4 < e ? s + 4 : e;
                v = s;
            }
            else
            {
                s -= 4;
                if (s < 0 || s < e)
                    s = e;
                v = s + 4;
            }
            shown_energy[x] = s;
            u8 lvl = ((v - 1) & 0xFF) >> 2;
            u8 col = lvl & 7;
            if (col >= 4)
                col ^= 7;
            u16 cell = col + mem_byte(table(0x44) + (lvl >> 4)) + mem_byte(table(0x48) + x);
            u8 code = mem_byte(table(rising ? 0x57 : 0x5D) + ((lvl >> 2) & 0x0F));
            put(cell, code, -1);
        }
        if (player.energy[x] >= 0x21)
            portrait[x] &= 0x7F;
        else
            portrait[x] |= 0x80;
    }
    u8 me = player.character;
    if (portrait[me] >= 0x82)
        portrait[me] -= 2;
    if (clock & 3)
        return;
    for (u16 x = 0; x < 2; x++)
    {
        u8 p = portrait[x];
        if (p & 0x80)
        {
            if (p >= 0x89)
                continue;
            portrait[x] = p + 1;
        }
        else if (p == 0)
            continue;
        else
            portrait[x] = p - 1;
        draw_portrait(x, portrait[x] & 1);
    }
}

// the level's end: $1731 in a tight loop, the shown score catches up at once
void status_catch_up(void) { shown_score = player.score; }
bool status_caught_up(void) { return shown_score == player.score; }

// $1731: the shown score counts towards the real one, two points a frame
static void score(void)
{
    static u32 drawn = 0xFFFFFFFF;
    for (u16 k = 0; k < 2 && shown_score != player.score; k++)
        shown_score += player.score > shown_score ? 1 : -1;
    if (shown_score == drawn)
        return;                         // (32-bit divisions cost the 68000: only on a change)
    drawn = shown_score;
    u32 v = shown_score > 999999 ? 999999 : shown_score;
    for (s16 k = 5; k >= 0; k--)
    {
        put(0xB1 + k, v % 10 + 1, -1);
        v /= 10;
    }
}

// $B5B4 / $1779: two-digit counters for ammo (left) and power (right)
static void counters(void);
void status_counters(void) { counters(); }
static void counters(void)
{
    put(0x79, player.ammo / 10 % 10 + 1, -1);
    put(0x7A, player.ammo % 10 + 1, -1);
    put(0x9D, player.power / 10 % 10 + 1, -1);
    put(0x9E, player.power % 10 + 1, -1);
}

// $C239: the six-cell meter under the eyes shows $10 (nothing raises it in this port yet)
static void danger_meter(void)
{
    s16 v = 0;
    if (v == meter)
        return;
    meter = v;
    s16 y = v >> 3;
    u8 last = (v >> 2) & 1 ? 0x97 : 0x98;
    for (u16 i = 0; i < 6; i++, y--)
        put(0x89 + i, y == 0 ? last : (y < 0 ? 0x98 : 0x96), -1);
}

// $C211 / $C267: the eyes blink and the side lamps keep their colour
static void colour_cycles(void)
{
    static const u8 EYES[] = {0x0C, 0x0D, 0x0E, 0x0F, 0x18, 0x19, 0x1A, 0x1B};
    static const u8 LAMPS[] = {0x3A, 0x3D, 0x10, 0x11, 0x12, 0x14, 0x15, 0x16, 0x17};
    if ((clock & 3) == 2)
        for (u16 i = 0; i < sizeof(EYES); i++)
            colour(EYES[i], ((clock & 4) >> 2) | 8);
    if ((clock & 3) == 3)
    {
        u8 c = mem_byte(table(0x181) + ((clock & 0) >> 2));     // ($19 special: 0 here)
        for (u16 i = 0; i < sizeof(LAMPS); i++)
            colour(LAMPS[i], c);
    }
}

// $A1BC: the message shows on odd counts, the eyes on even ones, each 10 frames
static void show_message(void)
{
    static const u8 CELLS[3] = {0x10, 0x38, 0x60};
    if (message_count == 0 || clock - message_time < 10)
        return;
    message_time = clock;
    message_count--;
    u8 x = message_count & 1 ? message : 0;
    u8 c = mem_byte(messages + x);
    for (u16 i = 0; i < 8; i++)
        for (u16 r = 0; r < 3; r++)
            put(CELLS[r] + i, mem_byte(messages + 1 + r * 8 + x + i), c);
}

void status_tick(void)
{
    clock++;
    energy();
    score();
    counters();
    danger_meter();
    colour_cycles();
    show_message();
}
