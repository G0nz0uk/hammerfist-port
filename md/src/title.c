// The title ($6544 / $1ECB / $A354) and the high scores ($8204 / $3203), as Godot's title.gd,
// high_scores.gd and game.gd's _high_scores. Both run on level 1's first screen with its
// status bar live, everything under the bar cleared as on the level's end screen
// (display_end_begin), the text in the title character set ($2000) in the C64's colours.
//
// The title: the big logo stays, each page's text is typed in, a character every 2 frames
// ($1CF0 with Y = 2). After the credits the two energies trade places every 64 frames, four
// times ($1F34: the meters slide, the low one's portrait flashes); then "HIGHEST SCORES" is
// typed and the table shown 192 steps of 2 frames, its lines cycling colours, and again.
// Any button starts the game. (The title tune is not in the ROM: it comes with the FM music.)
//
// The high scores, after GAME OVER or the game's end: a score that beats an entry goes in
// ($8206) and is named: "O.K." and "MAKE YOUR MARK..." typed, the table under "HIGHEST
// SCORES", then three letters, each starting where the last one was left: up / left the
// letter before, down / right the one after (A-Z and the dot, round), fire the next ($82CE,
// a step every 2 frames; up and down repeat while held, $82E3). The table then shows 32
// steps (fire cuts it short) and the title comes back ($651B). A score that doesn't go in:
// the title at once. (The name YCY wakes up the C64's F3 skip, $8337: the ROM has no F3.)
#include "title.h"
#include "title_data.h"
#include "levels.h"
#include "player.h"
#include "status.h"
#include "display.h"
#include "sound.h"

#define TYPE_FRAMES 2
#define SWAP_FRAMES 64
#define SWAPS 4
#define SCORES_HOLD (0xC0 * 2)                    // $A354: LDA #$C0, $1E40 with A = 2
#define LOGO_ROWS 8                               // rows 5-12: the logo, shown whole
#define HS_SHOW 32                                // $8348: LDA #$20

bool title_on, scores_on;
static u16 clock, typed, phase_start, page;
static u8 phase;                                  // 0 typing, 1 swapping, 2 the table held
static u16 begin_at;                              // (the first tick after the screen is drawn)

// $3203's lines: " 1ST...035000...JAT " at these cells, colours cycling ($32B7, $32CA)
static const u16 CELLS[5] = {0x262, 0x2B2, 0x302, 0x352, 0x3A2};
static const char PLACES[5][4] = {"1ST", "2ND", "3RD", "4TH", "5TH"};
static const u8 CYCLE[16] = {1, 7, 3, 5, 4, 5, 3, 7, 6, 6, 6, 6, 2, 2, 2, 2};

static u8 screen_code(u8 c)                       // $1D26: text to the title set's codes
{
    if (c == 0x20)
        return 0;
    return (c + (c >= 0x40 ? 0xCA : 0xD1)) & 0xFF;
}

static void put_char(u16 cell, u8 c, u8 colour)
{
    u8 code = screen_code(c);
    if (code)
        display_end_char(cell, code, colour);
    else
        display_end_blank(cell);
}

// `text` from `cell`, its first `count` characters
static void put_text(u16 cell, const char *text, u8 colour, u16 count)
{
    for (u16 k = 0; text[k] && k < count; k++)
        put_char(cell + k, text[k], colour);
}

static void table_line(u16 i, char *out)          // " 1ST...035000...JAT "
{
    u32 s = levels_carry.hs_score[i];
    if (s > 999999)
        s = 999999;
    char *p = out;
    *p++ = ' ';
    for (u16 k = 0; k < 3; k++) *p++ = PLACES[i][k];
    for (u16 k = 0; k < 3; k++) *p++ = '[';
    for (s16 k = 5; k >= 0; k--, s /= 10) p[k] = '0' + s % 10;
    p += 6;
    for (u16 k = 0; k < 3; k++) *p++ = '[';
    for (u16 k = 0; k < 3; k++) *p++ = levels_carry.hs_name[i][k];
    *p++ = ' ';
    *p = 0;
}

// the table as redraw `n` shows it (from 0 after $33 was cleared); line `naming` flashes
static void draw_table(u16 n, s16 naming)
{
    char line[24];
    for (u16 i = 0; i < 5; i++)
    {
        u16 offset = (s16)i == naming ? 8 : 0;
        table_line(i, line);
        put_text(CELLS[i], line, CYCLE[offset + ((n * 5 + i + 1) & 7)], 0xFFFF);
    }
}

// --- the title ---

static u16 total_chars(void)
{
    const TitlePage *pg = &title_pages[page];
    u16 n = 0;
    for (u16 r = 0; r < pg->row_count; r++)
        n += pg->rows[r][2] - pg->rows[r][1] + 1;
    return n;
}

// the page: the logo rows whole, the rest black until typed
static void show_page(u16 n)
{
    page = n;
    typed = 0;
    phase = 0;
    display_end_begin();
    const TitlePage *pg = &title_pages[n];
    display_title_page(pg);
    for (u16 i = 0; i < LOGO_ROWS * 40; i++)
        display_title_cell(200 + i, pg->map[i]);
}

// the next character typed (blank cells of a row count too)
static void type_one(void)
{
    const TitlePage *pg = &title_pages[page];
    u16 left = typed;
    for (u16 r = 0; r < pg->row_count; r++)
    {
        u16 w = pg->rows[r][2] - pg->rows[r][1] + 1;
        if (left < w)
        {
            u16 cell = pg->rows[r][0] * 40 + pg->rows[r][1] + left;
            display_title_cell(cell, pg->map[cell - 200]);
            break;
        }
        left -= w;
    }
    typed++;
}

static void stand_in(void)                        // the status bar's stand-in player
{
    player.energy[0] = player.energy[1] = 0xC0;
    player.ammo = player.power = 0;
    player.score = 0;
    player.visible = FALSE;
}

void title_start(void)
{
    title_on = TRUE;
    scores_on = FALSE;
    clock = 0;
    begin_at = 2;
    stand_in();
    status_catch_up();
    display_hide_actors = TRUE;
    sound_forced_music = FALSE;
    sound_music(0xFFFF);                          // (no title tune yet)
}

bool title_tick(u16 pad, u16 last)
{
    clock++;
    if (begin_at)
    {
        if (--begin_at == 0)
            show_page(0);
        return FALSE;
    }
    if (pad & ~last & (BUTTON_A | BUTTON_B | BUTTON_C | BUTTON_START | BUTTON_DIR))
        return TRUE;                              // any button: the game
    switch (phase)
    {
    case 0:
        if (clock % TYPE_FRAMES == 0)
        {
            type_one();
            if (typed >= total_chars())
            {
                phase = page == 0 ? 1 : 2;
                phase_start = clock;
            }
        }
        break;
    case 1:
    {
        u16 t = clock - phase_start;
        if (t > 0 && t % SWAP_FRAMES == 0)
        {
            bool first_full = player.energy[0] >= 0x21;
            player.energy[0] = first_full ? 0x20 : 0xC0;
            player.energy[1] = first_full ? 0xC0 : 0x20;
            if (t >= SWAP_FRAMES * SWAPS)
            {
                player.energy[0] = player.energy[1] = 0xC0;
                show_page(1);
            }
        }
        break;
    }
    case 2:
        if (clock - phase_start >= SCORES_HOLD)
            show_page(0);
        else if ((clock - phase_start) % 2 == 0)
            draw_table((clock - phase_start) / 2, -1);
        break;
    }
    return FALSE;
}

// --- the high scores ---

static const struct { u16 cell; const char *text; u8 colour; } HS_TEXTS[3] = {
    {0x151, "O[K[", 1}, {0x19C, "MAKE YOUR MARK[[[", 1}, {0x215, "HIGHEST SCORES", 7}};
static s16 row, n_step, show;
static u16 pos, wait;
static u8 letter, edges, last_joy;

// $8206: where the score goes (it must beat the entry), or -1; the ones below move down
static s16 insert(u32 score)
{
    for (u16 i = 0; i < 5; i++)
        if (score > levels_carry.hs_score[i])
        {
            for (u16 j = 4; j > i; j--)
            {
                levels_carry.hs_score[j] = levels_carry.hs_score[j - 1];
                memcpy(levels_carry.hs_name[j], levels_carry.hs_name[j - 1], 3);
            }
            levels_carry.hs_score[i] = score;
            memset(levels_carry.hs_name[i], ' ', 3);
            return i;
        }
    return -1;
}

void scores_start(void)
{
    row = insert(player.score);
    if (row < 0)
    {
        title_start();
        return;
    }
    scores_on = TRUE;
    title_on = FALSE;
    display_hide_actors = TRUE;
    player.visible = FALSE;
    sound_forced_music = TRUE;                    // $13B3 | 1
    clock = 0;
    typed = 0;
    begin_at = 2;
    n_step = -1;
    show = -1;
    pos = 0;
    wait = 0;
    letter = 'A';
    edges = 0;
    last_joy = 0xFF;
}

static u16 hs_chars(void)
{
    u16 n = 0;
    for (u16 t = 0; t < 3; t++)
        n += strlen(HS_TEXTS[t].text) + 1;        // ($1CF0 waits on the end byte too)
    return n;
}

static void hs_type_one(void)
{
    u16 left = typed;
    for (u16 t = 0; t < 3; t++)
    {
        u16 len = strlen(HS_TEXTS[t].text);
        if (left < len)
        {
            put_char(HS_TEXTS[t].cell + left, HS_TEXTS[t].text[left], HS_TEXTS[t].colour);
            break;
        }
        if (left == len)
            break;                                // (the end byte's wait)
        left -= len + 1;
    }
    typed++;
}

bool scores_tick(u8 joy)
{
    clock++;
    if (begin_at)
    {
        if (--begin_at == 0)
            display_end_begin();
        return FALSE;
    }
    edges |= ~joy & (joy ^ last_joy) & 0x1F;      // $676C: presses
    last_joy = joy;
    if (typed < hs_chars())
    {
        if (clock % TYPE_FRAMES == 0)
            hs_type_one();
        return FALSE;
    }
    if (wait > 1)
    {
        wait--;
        return FALSE;
    }
    wait = 2;                                     // $1E40 with A = 2
    u8 e = edges;
    edges = 0;
    if (show >= 0)
    {
        show--;
        if (show == 0 || (e & J_FIRE))
            return TRUE;                          // the title
    }
    else if (n_step >= 0)
    {
        if (e == 0)
            last_joy |= J_UP | J_DOWN;            // $82E3: held up / down count again
        if (e & (J_UP | J_LEFT))
        {
            letter--;
            if (letter < 0x41)
                letter += 0x1B;
        }
        if (e & (J_DOWN | J_RIGHT))
        {
            letter++;
            if (letter >= 0x5C)
                letter -= 0x1B;
        }
        if (e & J_FIRE)
            pos++;
        if (pos == 3)
        {
            row = -1;                             // ($3201,X = 0: the line stops flashing)
            show = HS_SHOW;
            n_step = -1;                          // ($A379: $33 = 0)
        }
    }
    if (show < 0 && n_step >= 0)
        levels_carry.hs_name[row][pos] = letter;
    n_step++;
    draw_table(n_step, row);
    return FALSE;
}
