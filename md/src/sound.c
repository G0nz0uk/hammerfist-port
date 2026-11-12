// Music and effects (Godot's sound.gd, from the C64's $32DA and $13B3).
#include "sound.h"
#include "audio.h"

u8 sound_mode = MODE_MUSIC;
bool sound_forced_effects, sound_forced_music;

typedef struct { const u8 *data; u32 len; u8 priority; } Sample;
#define S(n, p) {n, sizeof(n), p}
static const Sample sfx[] = {
    S(snd_sfx_00, 32), S(snd_sfx_01, 32), S(snd_sfx_02, 32), S(snd_sfx_03, 88), S(snd_sfx_04, 96),
    S(snd_sfx_05, 100), S(snd_sfx_06, 104), S(snd_sfx_07, 184), S(snd_sfx_08, 80), S(snd_sfx_09, 0),
    S(snd_sfx_10, 0), S(snd_sfx_11, 0), S(snd_sfx_12, 0), S(snd_sfx_13, 0), S(snd_sfx_14, 0),
    S(snd_sfx_15, 0), S(snd_sfx_16, 0),
};
static const SoundPCMChannel CH[3] = {SOUND_PCM_CH1, SOUND_PCM_CH2, SOUND_PCM_CH3};
static const u16 MASK[3] = {SOUND_PCM_CH1_MSK, SOUND_PCM_CH2_MSK, SOUND_PCM_CH3_MSK};
static u8 priority[3];
static u16 tune = 0xFFFF;
static bool intro;                          // the game tune's intro is playing (its loop next)



void sound_init(void)
{
#ifndef NO_SOUND
    Z80_loadDriver(Z80_DRIVER_XGM2, TRUE);
#endif
}

static void start_music(void)
{
#ifdef NO_SOUND
    return;
#endif
    XGM2_stopPCM(SOUND_PCM_CH1);
    intro = FALSE;
    if (tune == 0xFFFF || (sound_mode != MODE_MUSIC && !sound_forced_music))
        return;
    if (tune == 0)
    {
        XGM2_playPCMEx(snd_game_intro, sizeof(snd_game_intro), SOUND_PCM_CH1, 15, FALSE, FALSE);
        intro = TRUE;
    }
    else
        XGM2_playPCMEx(snd_level_end, sizeof(snd_level_end), SOUND_PCM_CH1, 15, FALSE, FALSE);
}

void sound_music(u16 t)
{
    tune = t;
    start_music();
}

// $32DA: a free voice (from the last), else the last whose effect has no higher priority
void sound_effect(u8 n)
{
    if ((sound_mode != MODE_EFFECTS && !sound_forced_effects) || n >= sizeof(sfx) / sizeof(sfx[0]))
        return;
    u8 p = sfx[n].priority;
    s16 v = -1;
    for (s16 x = 2; x >= 0; x--)
        if (!XGM2_isPlayingPCM(MASK[x]))
        {
            v = x;
            break;
        }
    if (v < 0)
        for (s16 x = 2; x >= 0; x--)
            if (p >= priority[x])
            {
                v = x;
                break;
            }
    if (v < 0)
        return;
    priority[v] = p;
    XGM2_playPCMEx(sfx[n].data, sfx[n].len, CH[v], 15, FALSE, FALSE);
}

// $98FC (F1; pad Start): music -> effects -> silence -> music
void sound_cycle_mode(void)
{
    sound_mode = (sound_mode + 1) % 3;
    for (u16 x = 0; x < 3; x++)
        XGM2_stopPCM(CH[x]);
    start_music();
    if (sound_mode == MODE_EFFECTS)
        sound_effect(SFX_SIREN);
}

void sound_tick(void)
{
#ifdef NO_SOUND
    return;
#endif
    // the game tune: its intro once, then its loop for ever
    if (intro && (sound_mode == MODE_MUSIC || sound_forced_music) && !XGM2_isPlayingPCM(SOUND_PCM_CH1_MSK))
    {
        intro = FALSE;
        XGM2_playPCMEx(snd_game_loop, sizeof(snd_game_loop), SOUND_PCM_CH1, 15, FALSE, TRUE);
    }
}
