// The level's end ($6660) and GAME OVER ($A06F), as Godot's game.gd: the play area cleared
// ($1FDC: sprites off), the level's closing lines typed in a character every 2 frames
// ($1CF0); the score caught up at once, then held (250 frames; GAME OVER 100) before
// what comes next (main.c).
// The closing lines are in the level's code: after JSR $1FDC, LDA #colour / JSR $1CF0 /
// screen offset / text / 0, as many as there are. GAME OVER's is the block followed by
// LDX #$64.
#include "ending.h"
#include "level.h"
#include "player.h"
#include "status.h"
#include "sound.h"
#include "display.h"

#define TYPE_FRAMES 2
#define END_HOLD 250
#define GAME_OVER_HOLD 100

bool ending_on;
static bool over;                     // GAME OVER, not the level's end
static u16 at, clock, hold;           // the next character's place in the code
static u16 cell;
static u8 colour;
static bool in_line;                  // between a line's offset and its 0

// (the C64's screen codes for the text's letters)
static u8 screen_code(u8 c)
{
    if (c == 0x20)
        return 0;
    return (c + (c >= 0x40 ? 0xCA : 0xD1)) & 0xFF;
}

static bool is_line(const u8 *b, u16 a)
{
    return b[a] == 0xA9 && b[a + 2] == 0x20 && b[a + 3] == 0xF0 && b[a + 4] == 0x1C;
}

// the first line of the level's closing lines (or GAME OVER's), 0 if none
static u16 find_lines(bool game_over)
{
    const u8 *b = level_image();
    for (u32 i = 0x3401; i + 8 < 0x10000; i++)
    {
        if (b[i] != 0x20 || b[i + 1] != 0xDC || b[i + 2] != 0x1F || b[i + 3] != 0xA9)
            continue;
        u16 a = i + 3;
        bool any = FALSE;
        while (is_line(b, a))
        {
            any = TRUE;
            a += 7;
            while (b[a])
                a++;
            a++;
        }
        if (any && game_over == (b[a] == 0xA2 && b[a + 1] == 0x64))
            return i + 3;
    }
    return 0;
}

void ending_start(bool game_over)
{
    if (ending_on)
        return;
    ending_on = TRUE;
    over = game_over;
    at = find_lines(game_over);           // (0: none, held at once)
    clock = 0;
    hold = 0;
    in_line = FALSE;
    if (!game_over)
    {
        sound_forced_music = TRUE;            // $13B3 | 1
        sound_music(1);                       // $8740: tune 3, the end of a level
        player_add_score(1000);               // $178F
    }
    display_end_begin();
}

bool ending_game_over(void) { return over; }

bool ending_tick(void)
{
    clock++;
    const u8 *b = level_image();
    if (at)
    {
        if (clock % TYPE_FRAMES)
            return FALSE;
        if (!in_line)
        {
            // a new line: its colour and place (it costs no frame of its own)
            colour = b[at + 1];
            cell = b[at + 5] | b[at + 6] << 8;
            at += 7;
            in_line = TRUE;
        }
        u8 c = b[at++];
        if (c == 0)
        {
            in_line = FALSE;                  // (the terminator waits too)
            if (!is_line(b, at))
                at = 0;                       // the last: held from the next frame
        }
        else
        {
            u8 code = screen_code(c);
            if (code)
                display_end_char(cell, code, colour);
            cell++;
        }
        return FALSE;
    }
    if (hold == 0)
        status_catch_up();
    hold++;
    return hold >= (over ? GAME_OVER_HOLD : END_HOLD);
}
