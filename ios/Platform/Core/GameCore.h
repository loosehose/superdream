#pragma once
#include <stdint.h>
#include <stddef.h>
#include <stdbool.h>

// One core, one owner on the display thread.
void gameAudio(float *left,float *right,uint32_t frames);
void gameClearAudio(void);
void gameClose(void);
int gameWidth(void);
int gameHeight(void);
double gameRate(void);
bool gameRecognizes(const char *path);
int gameBoot(const char *rom, const char *save);
bool gameRestore(const void *data, size_t length);
bool gameSave(void *data);
#if defined(__APPLE__)
#include <TargetConditionals.h>
#if TARGET_OS_MACCATALYST || defined(STUDIO_CHECKPOINT_TEST)
// Mac reference host only. The core owns the size of its flat state.
size_t macCheckpointSize(void);
#endif
#endif
void gameStep(int buttons);
const uint32_t *gameVideo(void);
// Host clock override for deterministic replays. Does not change save data.
void gameSetClock(bool fixed, int64_t milliseconds);

// --- Native mGBA Cheat Engine (Action Replay / GameShark / CodeBreaker / Raw) ---
void gameClearCheats(void);
bool gameAddCheat(const char *name, const char *lines, bool enabled);

// --- Live Pokémon Emerald (Rev 0) Battle Frontier & Wild Spawner Engine ---
typedef struct {
    uint16_t species;      // 0 = normal wild encounters, 1..386 = National Dex species
    uint8_t  level;        // 0 = area natural level, 1..100 = override wild level
    uint8_t  nature;       // 25 = keep random, 0..24 = exact Nature
    uint8_t  shiny;        // 0 = keep, 1 = Force Shiny
    uint8_t  perfectIVs;   // 0 = keep, 1 = Force 31/31/31/31/31/31 IVs
    uint8_t  abilitySlot;  // 2 = keep, 0 = Ability 1, 1 = Ability 2
} GameWildConfig;

typedef struct {
    uint8_t  partySlot;    // actual 0..5 index in gPlayerParty
    uint16_t internalSpecies;
    uint16_t nationalSpecies;
    uint8_t  level;
    uint8_t  nature;       // 0..24
    uint8_t  isShiny;
    uint8_t  isEgg;
    uint8_t  abilitySlot;  // 0 or 1
    uint8_t  hasSecondAbility;
    uint8_t  ivs[6];       // HP, Atk, Def, Spe, SpA, SpD
    uint8_t  evs[6];       // HP, Atk, Def, Spe, SpA, SpD
    uint16_t stats[6];     // MaxHP, Atk, Def, Spe, SpA, SpD
    uint16_t hp;
    uint16_t heldItem;
    char     name[24];
    char     ability1[24];
    char     ability2[24];
} GamePartySlot;

typedef struct {
    uint8_t setNature;      // 25 = keep, 0..24 = set exact Nature
    uint8_t setShiny;       // 2 = keep, 0 = normal, 1 = Shiny
    uint8_t setPerfectIVs;  // 0 = keep, 1 = 31/31/31/31/31/31
    uint8_t setEVSpread;    // 0 = keep, 1..8 = competitive Battle Frontier presets / reset
    uint8_t setLevel;       // 0 = keep, 1..100 = set exact Level + XP
    uint8_t setAbilitySlot; // 2 = keep, 0 = Ability 1, 1 = Ability 2
    uint8_t healAndPP;      // 0 = no, 1 = full HP + cure status + full PP
    uint8_t setMaxPP;       // 0 = no, 1 = apply 3 PP Ups to all 4 moves
    uint16_t setHeldItem;   // 0xFFFF = keep, 0 = none, else Gen 3 item ID
} GamePartyEdit;

void gameSetWildConfig(const GameWildConfig *cfg);
bool gameGetWildConfig(GameWildConfig *out);
bool gameIsEmeraldLive(void);
int  gameReadPartySlots(GamePartySlot out[6]);
bool gameEditPartySlot(int slot, const GamePartyEdit *edit);
bool gameGiveAllTMs(void);
bool gameGiveMasterBalls(int qty);
bool gameGiveFrontierKit(void);
bool gameGiveMaxMoneyAndBP(void);
bool gameUnlockNationalDex(void);
int  gameCountBadEggs(void);
int  gameRemoveBadEggs(void);
bool gameGetSpeciesName(int national, char out[24]);
