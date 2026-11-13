// Hammerfist for the Mega Drive ("md"). See md/PLAN.md.
//
// Pad: D-pad moves (as the C64 joystick), A or B = fire, C = flip the look (C64 <-> v2).
//
// Each frame runs as game.gd's _physics_process: the player, (the actors: to do), the
// level; then what is on screen.
#include <genesis.h>
#include "levels.h"
#include "level1.h"
#include "level.h"
#include "player.h"
#include "display.h"
#include "rng.h"
#include "fx.h"
#include "arcs.h"
#include "marks.h"
#include "sound.h"
#include "status.h"
#include "ending.h"
#include "cart.h"
#include "actors.h"
#include "title.h"

// Test mode (tools/md/compare.py): the test sets test_magic and puts each game frame's
// joystick byte in test_joy; the game writes its state to test_rec after every frame and
// counts frames in test_frame. Field order is fixed: compare.py reads them by offset.
typedef struct
{
    u16 frame;
    s16 x, y;
    u8 pose, act, step, face, phase, chr, morph, dly, screen, visible;
    u8 energy0, energy1;
    u16 t_player, t_level, t_display;   // BENCH: TV frames per 100 calls
} TestRec;
volatile u16 test_magic;
volatile u8 test_joy;
volatile u16 test_frame;
volatile u8 test_entrance;        // test: start here (+1; 0 = the level's start)
volatile TestRec test_rec;
volatile u8 test_look;            // test: 1 the C64 look, 2 the v2 look (0: as the pad says)
volatile u8 test_no_actors;       // test: no enemies (Godot's --no-actors)
volatile u8 test_actors[MAX_ACTORS][12];  // test: per actor used, x (2), y, state, hp, face, anim (2), pose (2), 0
volatile u8 test_smash;           // test: with test_wreck, only this breakable (+1) is hit till it breaks
volatile u16 test_wreck;
volatile u16 test_dma_max, test_dma_n, test_dma_sum, test_dma_cnt;   // (sum: transfer size / 16, cnt: transfers queued, added up)
// test: a sampling profiler (tools/md/sample.py): a line interrupt every 4 lines notes
// where the 68000 is (every 8 lines, up to 32 a frame; sample.py reads and clears them each frame)
volatile u8 test_sample;
__attribute__((used)) volatile u16 test_samp_n;
__attribute__((used)) volatile u32 test_samp_pc[32];
void __attribute__((naked)) samp_hint(void)
{
    __asm__ volatile(
        "move.l %d0,-(%sp)\n\t"
        "move.l %a0,-(%sp)\n\t"
        "move.w test_samp_n,%d0\n\t"
        "cmp.w #32,%d0\n\t"
        "bcc.s 1f\n\t"
        "addq.w #1,test_samp_n\n\t"
        "lsl.w #2,%d0\n\t"
        "lea test_samp_pc,%a0\n\t"
        "move.l 10(%sp),0(%a0,%d0.w)\n\t"
        "1: move.l (%sp)+,%a0\n\t"
        "move.l (%sp)+,%d0\n\t"
        "rte");
}
volatile u16 test_vb_lines;
volatile u16 test_poke_addr; volatile u8 test_poke_val;   // test: a byte of the level's memory set at the start (Godot's --poke)
volatile u8 test_level;              // test: start on this level (Godot's --level)
volatile u8 test_energy;             // test: both energies set to this - 1 at the start (Godot's --energy)
volatile u16 test_end;                 // test: the level ends (as switch 8 on screen 7) at this frame
volatile u8 test_pace;          // test: pace the game at 50 game frames a second as when played (test mode: off)
volatile u8 test_check_plane;   // test: display_check_plane after each blank
volatile u8 test_open_door;    // test: door n - 1 opened at test_wreck's frame (Godot's --open-door)
volatile u8 test_calib;     // test: a loop of known length each frame (prof 29)
volatile u32 test_prof[32]; volatile u16 test_prof_on;
static u16 prof_last;
volatile u16 test_work_now, test_work_last;
volatile u16 test_prof_frame[32], test_prof_last[32];   // test: each part's lines in this frame, the last
void prof(u16 k)
{
    if (test_magic != 0x7E57 || !test_prof_on)
        return;                                 // (when profiling only: prof.py, heavy.py)
    // (the counter is 8 bits and, on NTSC, jumps back from $EA to $E5 at line 235: a small
    // step back is that jump, a few lines on, not a whole frame)
    u16 v = GET_VCOUNTER;
    u16 back = (prof_last - v) & 0xFF;
    u16 d = back && back <= 6 ? 6 - back : (v - prof_last) & 0xFF;
    prof_last = v;
    if (test_prof_on && k < 32) test_prof[k] += d;
    if (k != 6)
    {
        test_work_now += d;
        if (test_prof_on && k < 32) test_prof_frame[k] += d;
    }
    else
    {
        test_work_last = test_work_now;         // (a frame's work, all but the blank's wait)
        test_work_now = 0;
        if (test_prof_on)
        {
            memcpy((void *)test_prof_last, (void *)test_prof_frame, sizeof(test_prof_frame));
            memset((void *)test_prof_frame, 0, sizeof(test_prof_frame));
        }
    }
}
volatile s16 test_mark_x, test_mark_y;  // test: from test_wreck's frame, a blow (or butt: test_smash 255) here each 20 frames          // test: at this frame every group on the screen is smashed (Godot's --wreck-all)

// At the blank: the finished frame's picture out (queued tiles, palettes and the sprite
// table, then the changed map rows), while the next frame's game logic runs (main loop)
static volatile bool frame_ready;
static void vint_send(void)
{
    if (!frame_ready)
    {
        JOY_update();
        return;
    }
    SYS_doVBlankProcessEx(IMMEDIATELY);            // (DMA queue with the Z80 kept off the bus; pads)
    display_send_rows();
    if (test_magic == 0x7E57 && test_check_plane)
        display_check_plane();
    u16 v = GET_VCOUNTER;                          // test: lines into the blank when its work is done
    test_vb_lines += v >= 0xE0 ? v - 0xE0 : v + 0x20;
    frame_ready = FALSE;
}

static void test_record(void)
{
    if (test_magic != 0x7E57)
        return;
    test_rec.frame = test_frame;
    test_rec.x = player.x;
    test_rec.y = player.y;
    test_rec.pose = player.pose;
    test_rec.act = player.action;
    test_rec.step = player.step;
    test_rec.face = player.facing;
    test_rec.phase = player.phase;
    test_rec.chr = player.character;
    test_rec.morph = player.morph;
    test_rec.dly = player.delay;
    test_rec.screen = screen;
    test_rec.visible = player.visible;
    test_rec.energy0 = player.energy[0];
    test_rec.energy1 = player.energy[1];
    for (u16 i = 0; i < MAX_ACTORS; i++)
    {
        const Actor *a = &actors[i];
        volatile u8 *r = test_actors[i];
        u16 pose = a->used ? mem_word(a->anim + a->anim_i) : 0;
        r[0] = a->used;
        r[1] = a->x >> 8; r[2] = a->x;
        r[3] = a->y; r[4] = a->state; r[5] = a->hp; r[6] = a->facing;
        r[7] = a->anim >> 8; r[8] = a->anim;
        r[9] = pose >> 8; r[10] = pose;
        r[11] = 0;
    }
    test_frame++;
}

// $AFF5 / _go_to_entrance
static void go_to_entrance(u16 n)
{
    // leaving while the level ends, or by its last exit ($AFF5: CMP #$25 in level 1): its end
    if (ending || n == level->last_exit || n >= level->entrance_count)
    {
        level_finish();
        return;
    }
    const Entrance *e = &level->entrances[n];
    entrance = n;                                  // $A7A2
    level_enter_screen(e->screen);
    actors_enter_screen(e->screen);
    player.x = e->x;
    player.y = e->y;
}

// _on_exit: a door keeps playing its walk-out
static void on_exit(u8 n)
{
    u8 keep = player.action, keep_step = player.step;
    go_to_entrance(n);
    player.action = keep;
    player.step = keep_step;
}

// $8167: both characters are spent. Play stops; the player sinks a line a frame while the
// figure is wiped from the feet up (row $33, 42 down to 0), the outline flashing ($8356)
// and the siren sounding each line. Once the score has caught up, GAME OVER ($A06F).
static const u8 DEATH_FLASH[8] = {0, 0, 0x0B, 0x0C, 0x0F, 0x0C, 0x0B, 0};
static s16 dying = -1;                             // $33

static void death_tick(void)
{
    if (dying > 42)
    {
        dying--;
        player_stand_to_die();
    }
    if (dying >= 0)
    {
        sound_effect(SFX_SIREN);
        player.cut = dying;
        player.y++;                                // INC $0315 / $0316
        player.outline_colour = DEATH_FLASH[dying & 7];
        dying--;
        if (dying < 0)
            dying = -2;                            // wiped: wait for the score
    }
    else if (status_caught_up())                   // $81E4
        ending_start(TRUE);
}

// The pad as the C64's $DC00 joystick byte (active low): A or B is fire.
static u8 joystick(u16 pad)
{
    u8 j = 0xFF;
    if (pad & BUTTON_UP) j &= ~J_UP;
    if (pad & BUTTON_DOWN) j &= ~J_DOWN;
    if (pad & BUTTON_LEFT) j &= ~J_LEFT;
    if (pad & BUTTON_RIGHT) j &= ~J_RIGHT;
    if (pad & (BUTTON_A | BUTTON_B)) j &= ~J_FIRE;
    return j;
}

static void on_struck(Rect b) { arcs_struck(b.x0, b.y0, b.x1, b.y1); }
static void on_shot(Rect b, bool up) { arcs_shot(b.x0, b.y0, b.x1, b.y1, up); }

int main(bool hard)
{
    // SGDK's DMA copy buffer: 5 KB, not its 8 KB (14 KB on PAL machines): the work RAM
    // is nearly all the game's (what is copied in one frame stays well under this)
    // the level: after the game's own restart (levels_go) the one whose banks are mapped,
    // and what it shows (the title, play, the high scores); switched on or the console's
    // Reset: level 1, the title
    bool carried = levels_carried();
    u8 mode = carried ? levels_carry.mode : GO_TITLE;
    u16 start = hard || carried ? levels_mapped() : 1;
    DMA_initEx(0, 0xFFFF, 5 * 1024);
    setRandomSeed(1);
    rng_seed(1);                                   // as Godot's replays: seed(1)
    // give a test (compare.py) 10 frames to switch test mode on before play starts
    for (u16 i = 0; i < 10 && test_magic != 0x7E57; i++)
        SYS_doVBlankProcess();
    if (test_magic == 0x7E57 && test_level)
        start = test_level;
    if (test_magic == 0x7E57 && !carried)
        mode = GO_PLAY;                            // (tests play at once)
    levels_select(start ? start : 1);              // (its data into the level window)
    display_init();
    sound_init();
    level_start(lv->data, lv->mem);
    player_init();
    player_on_exit = on_exit;
    player_on_effect = display_effect;
    player_on_struck = on_struck;
    player_on_shot = on_shot;
    player_on_wall = marks_wall;
    player_on_show = display_player_show;
    PAL_setColors(48 + 7, fx_palette, 7, DMA);     // the v2 effects' fire colours
    SYS_setVIntCallback(vint_send);
    go_to_entrance(0);
    player.riding = TRUE;                          // $69C7: beamed in at the level start
    if (carried)
    {
        player.score = levels_carry.score;         // $6388: the last level's ($08-$0A)
    }
    if (test_magic == 0x7E57 && test_energy)
        player.energy[0] = player.energy[1] = test_energy - 1;
    if (test_magic == 0x7E57 && test_poke_addr)
        mem_put(test_poke_addr, test_poke_val);
    if (test_magic == 0x7E57 && test_entrance)
    {
        go_to_entrance(test_entrance - 1);         // as Godot's --entrance=N (after the start)
        player.riding = FALSE;
    }

#ifdef BENCH
    display_draw_screen();
    {
        u32 f0 = vtimer;
        for (u16 i = 0; i < 100; i++) player_tick(0xFF);
        u32 f1 = vtimer;
        for (u16 i = 0; i < 100; i++) level_tick();
        u32 f2 = vtimer;
        for (u16 i = 0; i < 100; i++) display_update();
        u32 f3 = vtimer;
        for (u16 i = 0; i < 100; i++) { level_tick(); display_update(); }
        u32 f4 = vtimer;
        test_rec.t_player = f1 - f0;
        test_rec.t_level = f2 - f1;
        test_rec.t_display = f3 - f2;
        test_rec.frame = f4 - f3;
        extern void level_bench(u16 *out);
        u16 lb[5];
        level_bench(lb);
        test_rec.x = lb[0]; test_rec.y = lb[1];
        test_rec.pose = lb[2]; test_rec.act = lb[3]; test_rec.step = lb[4];
        test_magic = 0xBE;
        while (TRUE) SYS_doVBlankProcess();
    }
#endif
    status_init();
    status_catch_up();                             // ($638E: the shown score too, $11-$13)
    status_counters();                             // (the counters as the captured bar has them)
    display_status_base();                         // (the captured pictures' bar)
    if (mode == GO_SCORES)                         // (the status bar as the game left it)
    {
        player.energy[0] = levels_carry.energy[0];
        player.energy[1] = levels_carry.energy[1];
        player.ammo = levels_carry.ammo;
        player.power = levels_carry.power;
    }
    sound_music(0);                                // the game's tune
    if (mode == GO_TITLE)
        title_start();
    else if (mode == GO_SCORES)
        scores_start();
    u16 last = 0;
    bool redraw = TRUE;
    while (TRUE)
    {
        u16 pad = JOY_readJoypad(JOY_1);
        u16 before = last;
        bool menu = title_on || scores_on;
        if ((pad & BUTTON_C) && !(last & BUTTON_C) && !ending_on && !menu)
        {
            look ^= 1;
            redraw = TRUE;
        }
        if ((pad & BUTTON_START) && !(last & BUTTON_START) && !menu)
            sound_cycle_mode();                    // the C64's F1: music, effects, silence
        last = pad;
        if (test_magic == 0x7E57 && test_look && look != test_look - 1u && !ending_on)
        {
            look = test_look - 1;
            redraw = TRUE;
        }

        prof(7);
        static bool sampling;
        if (test_magic == 0x7E57 && test_sample && !sampling)
        {
            sampling = TRUE;
            SYS_setHIntCallback(samp_hint);
            VDP_setHIntCounter(7);
            VDP_setHInterrupt(TRUE);
        }
        if (test_magic == 0x7E57 && test_calib)
        {
            prof(28);
            u16 c = 999;
            __asm__ volatile("1: nop\n\t dbra %0, 1b" : "+d"(c));   // 1000 x 14 cycles: 28.7 lines
            prof(29);
        }
        if (title_on)
        {
            if (title_tick(pad, before))
            {
                levels_carry.score = 0;            // a new game
                levels_go(1, GO_PLAY);
            }
            status_tick();
            test_record();
            goto drawn;
        }
        if (scores_on)
        {
            if (scores_tick(test_magic == 0x7E57 ? test_joy : joystick(pad)))
                title_start();                     // ($651B: the title again)
            status_tick();
            test_record();
            goto drawn;
        }
        if (ending_on)
        {
            // the level's end screen: only it and the status bar run
            // then the next level, the score kept; after the last, or GAME OVER: the high
            // scores ($8204), on level 1's first screen, then the title
            if (ending_tick(test_magic == 0x7E57 ? test_joy : joystick(pad)))
            {
                levels_carry.score = player.score;
                levels_carry.energy[0] = player.energy[0];
                levels_carry.energy[1] = player.energy[1];
                levels_carry.ammo = player.ammo;
                levels_carry.power = player.power;
                if (ending_game_over() || level->number >= LEVEL_COUNT)
                    levels_go(1, GO_SCORES);
                else
                    levels_go(level->number + 1, GO_PLAY);
            }
            status_tick();
            test_record();
            goto drawn;
        }
        if (dying != -1)
        {
            death_tick();
            status_tick();
            test_record();
            goto drawn;
        }
        player_tick(test_magic == 0x7E57 ? test_joy : joystick(pad));
        prof(0);
        actors_enabled = !(test_magic == 0x7E57 && test_no_actors);
        actors_tick();
        prof(14);
        level_tick();
        prof(1);
        status_tick();
        prof(2);
        if (test_magic == 0x7E57 && test_mark_x && test_frame >= test_wreck && (test_frame - test_wreck) % 20 == 0)
            marks_wall(test_mark_x, test_mark_y, test_smash == 255);
        else if (test_magic == 0x7E57 && test_wreck && test_frame == test_wreck)
        {
            if (test_open_door)
                state_open_door(test_open_door - 1);
            else if (test_smash)
                level_smash(test_smash - 1);
            else
                level_wreck_all();
        }
        if (test_magic == 0x7E57 && test_end && test_frame == test_end)
            level_start_ending();
        if (player.spent && dying == -1)
            dying = 43;                            // (the rest of this frame still ran)
        else if (level_over)
            ending_start(FALSE);                   // ($6660, as the frame ends)
        test_record();
    drawn:
        prof(3);
        display_fx_tick();                         // (v2's effects: in the wait below's time)
        prof(10);
        while (frame_ready)                        // (the last picture not sent yet: its map
            ;                                      // rows, tiles and sprites must go first)
        prof(6);

        if (screen_new)                            // a new screen
            redraw = TRUE;
        if (redraw && !display_end)
        {
            display_draw_screen();
            redraw = FALSE;
        }
        prof(15);
        display_update();
        prof(4);
        sound_tick();
        {
            extern volatile u16 test_dma_max, test_dma_n, test_dma_sum, test_dma_cnt;
            u16 q = DMA_getQueueTransferSize();
            if (q > test_dma_max) test_dma_max = q;
            test_dma_sum += q >> 4;
            test_dma_cnt += DMA_getQueueSize();
            if (DMA_getQueueSize() > test_dma_n) test_dma_n = DMA_getQueueSize();
        }
        prof(5);
        frame_ready = TRUE;                        // the blank sends it (vint_send)
        // The C64's speed: 50 game frames a second, on a 60 Hz TV too (5 TV frames' worth
        // of credit for 6 game frames there). The next frame's game logic starts at once,
        // and only its drawing waits for this picture to be sent: before, the 68000 sat
        // waiting for the blank after each frame, and a frame a line over a TV frame took
        // two (in a fight about half did, on 60 Hz at 60 a second: the game crawled).
        if (test_magic == 0x7E57 && !test_pace)
        {
            while (frame_ready)                    // (tests: as before, a frame a blank, its
                ;                                  // input read after the blank)
        }
        else
        {
            static u32 pace_vt;
            static s16 credit;
            u16 per = SYS_isPAL() ? 6 : 5;
            credit += (s16)(vtimer - pace_vt) * per;
            pace_vt = vtimer;
            if (credit > 12)
                credit = 12;                       // (a long stall, a screen drawn: no rush after)
            credit -= 6;
            while (credit < 0)                     // ahead: wait for the next blank
            {
                u32 t = vtimer;
                while (vtimer == t)
                    ;
                credit += (s16)(vtimer - pace_vt) * per;
                pace_vt = vtimer;
            }
        }
    }
    return 0;
}
