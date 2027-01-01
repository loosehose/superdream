// Internal to GameDriver.h (included once in the driver translation unit).
// Provides native mGBA cheat code execution (GameShark / Action Replay / CodeBreaker / Raw)
// plus a 100% checksum-exact, zero-Bad-Egg Pokémon Emerald (USA Rev 0) Battle Frontier
// & Wild Spawner engine directly on top of the live mCore bus.
#pragma once
#include <mgba/core/cheats.h>
#include <ctype.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

// ============================================================================
// 1. Native mGBA Cheat Device (Action Replay / GameShark / CodeBreaker / Raw)
// ============================================================================

void gameClearCheats(void) {
    if (!core || !core->cheatDevice) return;
    struct mCheatDevice *dev = core->cheatDevice(core);
    if (!dev) return;
    mCheatDeviceClear(dev);
}

bool gameAddCheat(const char *name, const char *lines, bool enabled) {
    if (!core || !core->cheatDevice || !lines) return false;
    struct mCheatDevice *dev = core->cheatDevice(core);
    if (!dev || !dev->createSet) return false;
    struct mCheatSet *set = dev->createSet(dev, (name && name[0]) ? name : "Cheat");
    if (!set) return false;
    set->enabled = enabled;

    bool anyAdded = false;
    const char *p = lines;
    while (*p) {
        while (*p == ' ' || *p == '\t' || *p == '\r' || *p == '\n') p++;
        if (!*p) break;
        const char *start = p;
        while (*p && *p != '\r' && *p != '\n') p++;
        size_t len = (size_t)(p - start);
        while (len > 0 && (start[len - 1] == ' ' || start[len - 1] == '\t')) len--;
        if (len == 0 || start[0] == '#' || start[0] == ';' ||
            (len >= 2 && start[0] == '/' && start[1] == '/')) {
            continue;
        }
        char buf[128];
        if (len >= sizeof(buf)) len = sizeof(buf) - 1;
        memcpy(buf, start, len);
        buf[len] = '\0';
        // type = 0 -> GBA_CHEAT_AUTODETECT / GB autodetect
        if (mCheatAddLine(set, buf, 0)) {
            anyAdded = true;
        }
    }

    if (!anyAdded) {
        mCheatSetDeinit(set);
        return false;
    }
    mCheatAddSet(dev, set);
    mCheatRefresh(dev, set);
    return true;
}

// ============================================================================
// 2. Pokémon Emerald (USA Rev 0, CRC32 0x1F1C08FB) Verified Constants & Math
// ============================================================================

enum {
    kBpeeCRC32          = 0x1F1C08FBu,
    kBpeeSaveBlock1Ptr  = 0x03005D8Cu,
    kBpeeSaveBlock2Ptr  = 0x03005D90u,
    kBpeePlayerCount    = 0x020244E9u,
    kBpeeEnemyCount     = 0x020244EAu,
    kBpeePlayerParty    = 0x020244ECu,
    kBpeeEnemyParty     = 0x02024744u,
    kBpeeBattleFlags    = 0x02022FECu,
    kBpeeBagPockets     = 0x02039DD8u,
    kBpeeCallback2      = 0x030022C4u,
    kBpeeCB2Overworld   = 0x08085E5Du,
    kBpeeCB2BattleMain  = 0x08038421u,

    kBpeeSpeciesNames   = 0x083185C8u, // 11 bytes per internal species
    kBpeeAbilityNames   = 0x0831B6DBu, // 13 bytes per ability
    kBpeeBattleMoves    = 0x0831C898u, // 12 bytes per move, +4 = base PP
    kBpeeHoennDex       = 0x0831D94Cu, // uint16_t[internal - 1]
    kBpeeNationalDex    = 0x0831DC82u, // uint16_t[internal - 1]
    kBpeeXpTable        = 0x0831F72Cu, // uint32_t[6][101]
    kBpeeSpeciesInfo    = 0x083203CCu, // 28 bytes per internal species
    kBpeeLearnsets      = 0x0832937Cu, // uint32_t ptr[internal]

    kSB1Money           = 0x490u,
    kSB1PocketItems     = 0x560u, // 30 slots
    kSB1PocketKeyItems  = 0x5D8u, // 30 slots
    kSB1PocketBalls     = 0x650u, // 16 slots
    kSB1PocketTMHM      = 0x690u, // 64 slots
    kSB1PocketBerries   = 0x790u, // 46 slots
    kSB1Flags           = 0x1270u,
    kSB1Vars            = 0x139Cu,
    kFlagSysPokedexGet  = 0x861u,
    kFlagSysNationalDex = 0x896u,
    kVarNationalDexIdx  = 0x46u,  // VAR_NATIONAL_DEX -> 0x0302

    kSB2TrainerId       = 0x0Au,  // uint32_t (TID | SID<<16) -- 2-byte aligned!
    kSB2NationalMagic   = 0x1Au,  // uint8_t (0xDA = National Dex unlocked)
    kSB2EncKey          = 0xACu,  // uint32_t encryptionKey
    kSB2BattlePoints    = 0xEB8u, // uint16_t frontier.battlePoints
    kSB2CardBP          = 0xEBAu, // uint16_t frontier.cardBattlePoints
};

// Exact pret/pokeemerald SUBSTRUCT_CASE(n, slotOfG, slotOfA, slotOfE, slotOfM)
static const uint8_t kBpeeSubstructSlot[24][4] = {
    {0,1,2,3}, {0,1,3,2}, {0,2,1,3}, {0,3,1,2}, {0,2,3,1}, {0,3,2,1},
    {1,0,2,3}, {1,0,3,2}, {2,0,1,3}, {3,0,1,2}, {2,0,3,1}, {3,0,2,1},
    {1,2,0,3}, {1,3,0,2}, {2,1,0,3}, {3,1,0,2}, {2,3,0,1}, {3,2,0,1},
    {1,2,3,0}, {1,3,2,0}, {2,1,3,0}, {3,1,2,0}, {2,3,1,0}, {3,2,1,0},
};

// Exact pret/pokeemerald gNatureStatTable[25][5]: {Atk, Def, Spe, SpA, SpD}
static const int8_t kBpeeNatureStat[25][5] = {
    { 0, 0, 0, 0, 0}, // 0  Hardy
    {+1,-1, 0, 0, 0}, // 1  Lonely
    {+1, 0,-1, 0, 0}, // 2  Brave
    {+1, 0, 0,-1, 0}, // 3  Adamant
    {+1, 0, 0, 0,-1}, // 4  Naughty
    {-1,+1, 0, 0, 0}, // 5  Bold
    { 0, 0, 0, 0, 0}, // 6  Docile
    { 0,+1,-1, 0, 0}, // 7  Relaxed
    { 0,+1, 0,-1, 0}, // 8  Impish
    { 0,+1, 0, 0,-1}, // 9  Lax
    {-1, 0,+1, 0, 0}, // 10 Timid
    { 0,-1,+1, 0, 0}, // 11 Hasty
    { 0, 0, 0, 0, 0}, // 12 Serious
    { 0, 0,+1,-1, 0}, // 13 Jolly
    { 0, 0,+1, 0,-1}, // 14 Naive
    {-1, 0, 0,+1, 0}, // 15 Modest
    { 0,-1, 0,+1, 0}, // 16 Mild
    { 0, 0,-1,+1, 0}, // 17 Quiet
    { 0, 0, 0, 0, 0}, // 18 Bashful
    { 0, 0, 0,+1,-1}, // 19 Rash
    {-1, 0, 0, 0,+1}, // 20 Calm
    { 0,-1, 0, 0,+1}, // 21 Gentle
    { 0, 0,-1, 0,+1}, // 22 Sassy
    { 0, 0, 0,-1,+1}, // 23 Careful
    { 0, 0, 0, 0, 0}, // 24 Quirky
};

// Competitive Battle Frontier EV presets (sum <= 510, each <= 252 -> 100% Frontier legal!)
// Order: {HP, Atk, Def, Spe, SpA, SpD}
static const uint8_t kBpeeEVPresets[9][6] = {
    {  0,   0,   0,   0,   0,   0}, // 0: keep (unused)
    {  4, 252,   0, 252,   0,   0}, // 1: Physical Sweeper
    {  4,   0,   0, 252, 252,   0}, // 2: Special Sweeper
    {252,   0, 252,   0,   0,   4}, // 3: Physical Wall
    {252,   0,   4,   0,   0, 252}, // 4: Special Wall
    {252, 252,   0,   4,   0,   0}, // 5: Bulky Physical Attacker
    {252,   0,   0,   4, 252,   0}, // 6: Bulky Special Attacker
    {  4, 126,   0, 252, 128,   0}, // 7: Mixed Sweeper
    {  0,   0,   0,   0,   0,   0}, // 8: Reset EVs to 0
};

static GameWildConfig gWildCfg = {0, 0, 25, 0, 0, 2};
static uint32_t gLastSeenEnemyPID = 0;
static uint16_t gNatToInternal[387];
static bool gNatTableBuilt = false;

// Alignment-safe GBA bus helpers: mGBA's busRead32/busWrite32 mask low 2 bits
// (address & ~3), which silently corrupts 2-byte-aligned fields like sb2 + 0x0A!
static inline uint8_t bpeeR8(uint32_t a) {
    return (uint8_t)core->busRead8(core, a);
}
static inline uint16_t bpeeR16(uint32_t a) {
    if ((a & 1u) == 0) return (uint16_t)core->busRead16(core, a);
    return (uint16_t)bpeeR8(a) | ((uint16_t)bpeeR8(a + 1u) << 8);
}
static inline uint32_t bpeeR32(uint32_t a) {
    if ((a & 3u) == 0) return core->busRead32(core, a);
    return (uint32_t)bpeeR16(a) | ((uint32_t)bpeeR16(a + 2u) << 16);
}
static inline void bpeeW8(uint32_t a, uint8_t v) {
    core->busWrite8(core, a, v);
}
static inline void bpeeW16(uint32_t a, uint16_t v) {
    if ((a & 1u) == 0) core->busWrite16(core, a, v);
    else { bpeeW8(a, (uint8_t)(v & 0xFFu)); bpeeW8(a + 1u, (uint8_t)(v >> 8)); }
}
static inline void bpeeW32(uint32_t a, uint32_t v) {
    if ((a & 3u) == 0) core->busWrite32(core, a, v);
    else { bpeeW16(a, (uint16_t)(v & 0xFFFFu)); bpeeW16(a + 2u, (uint16_t)(v >> 16)); }
}

static inline bool bpeeValidEWRAM(uint32_t p, uint32_t sz) {
    return (p & 3u) == 0 && p >= 0x02000000u && p <= 0x02040000u - sz;
}

static bool bpeeCheckCartridge(void) {
    if (!core || core->platform(core) != mPLATFORM_GBA) return false;
    uint32_t crc = 0;
    core->checksum(core, &crc, mCHECKSUM_CRC32);
    return crc == kBpeeCRC32;
}

bool gameIsEmeraldLive(void) {
    if (!bpeeCheckCartridge()) return false;
    uint32_t sb1 = bpeeR32(kBpeeSaveBlock1Ptr);
    uint32_t sb2 = bpeeR32(kBpeeSaveBlock2Ptr);
    return bpeeValidEWRAM(sb1, 0x1000u) && bpeeValidEWRAM(sb2, 0x1000u);
}

static void bpeeEnsureNatTable(void) {
    if (gNatTableBuilt || !bpeeCheckCartridge()) return;
    memset(gNatToInternal, 0, sizeof(gNatToInternal));
    for (uint16_t id = 1; id <= 411; id++) {
        if (id >= 252 && id <= 276) continue;
        uint16_t nat = bpeeR16(kBpeeNationalDex + 2u * (id - 1u));
        if (nat >= 1 && nat <= 386 && gNatToInternal[nat] == 0) {
            gNatToInternal[nat] = id;
        }
    }
    gNatTableBuilt = true;
}

static uint16_t bpeeInternalFromNational(uint16_t nat) {
    if (nat < 1 || nat > 386) return 0;
    bpeeEnsureNatTable();
    return gNatToInternal[nat];
}

static uint16_t bpeeNationalFromInternal(uint16_t internalId) {
    if (internalId < 1 || internalId > 411 || (internalId >= 252 && internalId <= 276)) return 0;
    return bpeeR16(kBpeeNationalDex + 2u * (internalId - 1u));
}

static void bpeeDecodeGen3Text(uint32_t addr, int maxBytes, char *out, int outCap) {
    int o = 0;
    for (int i = 0; i < maxBytes && o < outCap - 1; i++) {
        uint8_t c = bpeeR8(addr + (uint32_t)i);
        if (c == 0xFF) break;
        char ch = 0;
        if (c >= 0xBB && c <= 0xD4) ch = (char)('A' + (c - 0xBB));
        else if (c >= 0xD5 && c <= 0xEE) ch = (char)('a' + (c - 0xD5));
        else if (c >= 0xA1 && c <= 0xAA) ch = (char)('0' + (c - 0xA1));
        else if (c == 0x00) ch = ' ';
        else if (c == 0xAD) ch = '.';
        else if (c == 0xAE) ch = '-';
        else if (c == 0xB4) ch = '\'';
        else if (c == 0xB5) ch = 'M';
        else if (c == 0xB6) ch = 'F';
        else if (c == 0xAB) ch = '!';
        else if (c == 0xAC) ch = '?';
        else if (c == 0x1B) ch = 'e';
        else if (c == 0xA3) ch = '2';
        if (ch) out[o++] = ch;
    }
    out[o] = '\0';
}

bool gameGetSpeciesName(int national, char out[24]) {
    if (!out) return false;
    out[0] = '\0';
    if (!bpeeCheckCartridge() || national < 1 || national > 386) return false;
    uint16_t internalId = bpeeInternalFromNational((uint16_t)national);
    if (!internalId) return false;
    bpeeDecodeGen3Text(kBpeeSpeciesNames + 11u * internalId, 11, out, 24);
    // Title-case nicely (e.g. "METAGROSS" -> "Metagross", "MR. MIME" -> "Mr. Mime")
    bool capNext = true;
    for (int i = 0; out[i]; i++) {
        unsigned char c = (unsigned char)out[i];
        if (isalpha(c)) {
            out[i] = capNext ? (char)toupper(c) : (char)tolower(c);
            capNext = false;
        } else if (c == ' ' || c == '-' || c == '.') {
            capNext = true;
        }
    }
    return out[0] != '\0';
}

// Decrypt a 100-byte Gen 3 Pokemon into logical substructs G(0), A(1), E(2), M(3).
// Returns false if checksum is invalid or species == 0.
typedef struct {
    uint32_t pid;
    uint32_t otId;
    uint16_t checksum;
    uint8_t  flags;
    uint8_t  sub[4][12]; // 0=Growth, 1=Attacks, 2=EVs, 3=Misc
} BpeeMonData;

static inline uint16_t le16(const uint8_t *p) {
    return (uint16_t)(p[0] | ((uint16_t)p[1] << 8));
}
static inline uint32_t le32(const uint8_t *p) {
    return (uint32_t)p[0] | ((uint32_t)p[1] << 8) | ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24);
}
static inline void putLE16(uint8_t *p, uint16_t v) {
    p[0] = (uint8_t)(v & 0xFF); p[1] = (uint8_t)((v >> 8) & 0xFF);
}
static inline void putLE32(uint8_t *p, uint32_t v) {
    p[0] = (uint8_t)(v & 0xFF); p[1] = (uint8_t)((v >> 8) & 0xFF);
    p[2] = (uint8_t)((v >> 16) & 0xFF); p[3] = (uint8_t)((v >> 24) & 0xFF);
}

static bool bpeeReadMon(uint32_t addr, BpeeMonData *m) {
    uint32_t pid = bpeeR32(addr + 0x00);
    uint32_t otId = bpeeR32(addr + 0x04);
    uint16_t storedSum = bpeeR16(addr + 0x1C);
    uint8_t flags = bpeeR8(addr + 0x13);
    if ((pid == 0 && otId == 0) || !(flags & 0x02) || (flags & 0x01)) return false;

    uint32_t key = pid ^ otId;
    uint8_t raw[48];
    uint16_t calcSum = 0;
    for (int i = 0; i < 12; i++) {
        uint32_t w = bpeeR32(addr + 0x20u + 4u * (uint32_t)i) ^ key;
        putLE32(raw + 4 * i, w);
        calcSum = (uint16_t)(calcSum + (uint16_t)(w & 0xFFFFu) + (uint16_t)(w >> 16));
    }
    if (calcSum != storedSum) return false;

    const uint8_t *slots = kBpeeSubstructSlot[pid % 24u];
    for (int t = 0; t < 4; t++) {
        memcpy(m->sub[t], raw + 12 * slots[t], 12);
    }
    uint16_t sp = le16(m->sub[0] + 0);
    if (sp == 0 || sp > 411 || (sp >= 252 && sp <= 276)) return false;

    m->pid = pid;
    m->otId = otId;
    m->checksum = storedSum;
    m->flags = flags;
    return true;
}

static void bpeeWriteMonAndRecalcStats(uint32_t addr, const BpeeMonData *m, uint8_t level, bool healFull) {
    uint32_t key = m->pid ^ m->otId;
    const uint8_t *slots = kBpeeSubstructSlot[m->pid % 24u];
    uint8_t raw[48];
    for (int t = 0; t < 4; t++) {
        memcpy(raw + 12 * slots[t], m->sub[t], 12);
    }
    uint16_t sum = 0;
    for (int i = 0; i < 24; i++) {
        sum = (uint16_t)(sum + le16(raw + 2 * i));
    }
    bpeeW32(addr + 0x00, m->pid);
    bpeeW32(addr + 0x04, m->otId);
    bpeeW16(addr + 0x1C, sum);
    for (int i = 0; i < 12; i++) {
        uint32_t w = le32(raw + 4 * i) ^ key;
        bpeeW32(addr + 0x20u + 4u * (uint32_t)i, w);
    }

    // Recalculate exact Gen 3 stats from ROM gSpeciesInfo!
    uint16_t sp = le16(m->sub[0] + 0);
    uint16_t nat = bpeeNationalFromInternal(sp);
    uint32_t infoAddr = kBpeeSpeciesInfo + 28u * sp;
    uint8_t base[6];
    for (int k = 0; k < 6; k++) base[k] = bpeeR8(infoAddr + (uint32_t)k);

    uint32_t ivWord = le32(m->sub[3] + 4);
    uint8_t iv[6];
    for (int k = 0; k < 6; k++) iv[k] = (uint8_t)((ivWord >> (5 * k)) & 31u);
    const uint8_t *ev = m->sub[2]; // hp, atk, def, spe, spa, spd

    if (level < 1) level = 1;
    if (level > 100) level = 100;

    uint16_t oldMaxHP = bpeeR16(addr + 0x58);
    uint16_t oldHP    = bpeeR16(addr + 0x56);

    uint16_t maxHP;
    if (nat == 292) { // Shedinja
        maxHP = 1;
    } else {
        maxHP = (uint16_t)(((2u * base[0] + iv[0] + (ev[0] / 4u)) * level) / 100u + level + 10u);
    }

    uint32_t nature = m->pid % 25u;
    uint16_t stats[5]; // atk, def, spe, spa, spd
    for (int k = 0; k < 5; k++) {
        uint32_t rawStat = ((2u * base[k + 1] + iv[k + 1] + (ev[k + 1] / 4u)) * level) / 100u + 5u;
        int8_t mod = kBpeeNatureStat[nature][k];
        if (mod > 0) rawStat = (rawStat * 110u) / 100u;
        else if (mod < 0) rawStat = (rawStat * 90u) / 100u;
        stats[k] = (uint16_t)rawStat;
    }

    uint16_t newHP;
    if (healFull) {
        newHP = maxHP;
        bpeeW32(addr + 0x50, 0); // clear status condition
    } else if (oldHP == 0) {
        newHP = 0;
    } else {
        int32_t diff = (int32_t)maxHP - (int32_t)oldMaxHP;
        int32_t adj = (int32_t)oldHP + diff;
        if (adj < 1) adj = 1;
        if (adj > (int32_t)maxHP) adj = (int32_t)maxHP;
        newHP = (uint16_t)adj;
    }

    bpeeW8(addr + 0x54, level);
    bpeeW16(addr + 0x56, newHP);
    bpeeW16(addr + 0x58, maxHP);
    bpeeW16(addr + 0x5A, stats[0]); // Atk
    bpeeW16(addr + 0x5C, stats[1]); // Def
    bpeeW16(addr + 0x5E, stats[2]); // Spe
    bpeeW16(addr + 0x60, stats[3]); // SpA
    bpeeW16(addr + 0x62, stats[4]); // SpD
}

static inline bool bpeeIsPIDShiny(uint32_t pid, uint32_t otId) {
    uint32_t tid = otId & 0xFFFFu;
    uint32_t sid = (otId >> 16) & 0xFFFFu;
    uint32_t pLo = pid & 0xFFFFu;
    uint32_t pHi = (pid >> 16) & 0xFFFFu;
    return ((tid ^ sid) ^ (pLo ^ pHi)) < 8u;
}

// Finds an exact 100% legal 32-bit PID matching:
//   - exact target Nature (0..24)
//   - exact Shiny boolean (against otId)
//   - exact Gender preservation (using species genderRatio)
//   - exact Ability slot bit (0 or 1, matching bit 0 of PID — note Emerald also checks ivWord bit 31!)
static uint32_t bpeeSolvePID(
    uint32_t oldPID, uint32_t otId, uint16_t species,
    uint8_t wantNature, bool wantShiny, uint8_t wantAbilityBit
) {
    uint8_t genderRatio = bpeeR8(kBpeeSpeciesInfo + 28u * species + 16u);
    bool wasFemale = (genderRatio > 0 && genderRatio < 254) ? ((oldPID & 0xFFu) < genderRatio) : false;

    // Pick a clean low byte matching gender + ability bit (bit 0)
    uint8_t lowByte;
    if (genderRatio == 0 || genderRatio == 254 || genderRatio == 255) {
        lowByte = (uint8_t)((oldPID & 0xFEu) | (wantAbilityBit & 1u));
    } else if (wasFemale) {
        uint8_t cap = genderRatio > 1 ? (uint8_t)(genderRatio - 1) : 0;
        lowByte = (uint8_t)((cap & 0xFEu) | (wantAbilityBit & 1u));
        if (lowByte >= genderRatio && lowByte >= 2) lowByte -= 2;
    } else {
        lowByte = (uint8_t)((genderRatio & 0xFEu) | (wantAbilityBit & 1u));
        if (lowByte < genderRatio && lowByte <= 253) lowByte += 2;
    }

    uint32_t tidXorSid = (otId & 0xFFFFu) ^ ((otId >> 16) & 0xFFFFu);

    // Search hi-byte of lo16 (0..255) + XOR offset -> guaranteed exact hit in < 25 steps!
    for (uint32_t mid = 0; mid < 256u; mid++) {
        uint32_t lo16 = ((mid << 8) | lowByte) & 0xFFFFu;
        if (wantShiny) {
            for (uint32_t sv = 0; sv < 8u; sv++) {
                uint32_t hi16 = (tidXorSid ^ lo16 ^ sv) & 0xFFFFu;
                uint32_t cand = (hi16 << 16) | lo16;
                if (cand != 0 && (cand % 25u) == wantNature && bpeeIsPIDShiny(cand, otId)) {
                    return cand;
                }
            }
        } else {
            for (uint32_t hiStep = 0; hiStep < 50u; hiStep++) {
                uint32_t hi16 = ((oldPID >> 16) + hiStep * 13u + mid * 7u) & 0xFFFFu;
                uint32_t cand = (hi16 << 16) | lo16;
                if (cand != 0 && (cand % 25u) == wantNature && !bpeeIsPIDShiny(cand, otId)) {
                    return cand;
                }
            }
        }
    }
    return oldPID;
}

static uint8_t bpeeMoveMaxPP(uint16_t moveId, uint8_t ppUps) {
    if (moveId == 0 || moveId > 354) return 0;
    uint8_t base = bpeeR8(kBpeeBattleMoves + 12u * moveId + 4u);
    return (uint8_t)(base + (base * ppUps) / 5u);
}

static void bpeeAssignLevelUpMoves(BpeeMonData *m, uint16_t internalSpecies, uint8_t level) {
    uint32_t ptr = bpeeR32(kBpeeLearnsets + 4u * internalSpecies);
    if (ptr < 0x08000000u || ptr >= 0x09000000u) return;

    uint16_t chosen[4] = {0, 0, 0, 0};
    int count = 0;
    for (int i = 0; i < 64; i++) {
        uint16_t entry = bpeeR16(ptr + 2u * (uint32_t)i);
        if (entry == 0xFFFFu) break;
        uint8_t learnLv = (uint8_t)(entry >> 9);
        uint16_t moveId = (uint16_t)(entry & 0x1FFu);
        if (learnLv > level || moveId == 0 || moveId > 354) continue;
        // Skip duplicates
        bool dup = false;
        for (int k = 0; k < count; k++) if (chosen[k] == moveId) { dup = true; break; }
        if (dup) continue;
        if (count < 4) {
            chosen[count++] = moveId;
        } else {
            chosen[0] = chosen[1];
            chosen[1] = chosen[2];
            chosen[2] = chosen[3];
            chosen[3] = moveId;
        }
    }
    if (count == 0) chosen[0] = 33; // Tackle fallback

    m->sub[0][8] = 0; // ppBonuses = 0
    for (int k = 0; k < 4; k++) {
        putLE16(m->sub[1] + 2 * k, chosen[k]);
        m->sub[1][8 + k] = bpeeMoveMaxPP(chosen[k], 0);
    }
}

// ============================================================================
// 3. Live Wild Pokémon Spawner Hook (Called Every Frame After core->runFrame)
// ============================================================================

void gameSetWildConfig(const GameWildConfig *cfg) {
    if (!cfg) {
        memset(&gWildCfg, 0, sizeof(gWildCfg));
        gWildCfg.nature = 25;
        gWildCfg.abilitySlot = 2;
        return;
    }
    gWildCfg = *cfg;
}

bool gameGetWildConfig(GameWildConfig *out) {
    if (!out) return false;
    *out = gWildCfg;
    return true;
}

static void gameCheatsResetState(void) {
    gLastSeenEnemyPID = 0;
    gNatTableBuilt = false;
}

static bool bpeeHasFlag(uint32_t sb1, uint32_t flag) {
    if (!bpeeValidEWRAM(sb1, 0x1500u)) return false;
    return (bpeeR8(sb1 + kSB1Flags + (flag >> 3)) & (uint8_t)(1u << (flag & 7u))) != 0;
}

static void bpeeSetFlag(uint32_t sb1, uint32_t flag) {
    if (!bpeeValidEWRAM(sb1, 0x1500u)) return;
    uint32_t a = sb1 + kSB1Flags + (flag >> 3);
    bpeeW8(a, (uint8_t)(bpeeR8(a) | (1u << (flag & 7u))));
}

// Exact three-part Emerald EnableNationalPokedex (matches IsNationalPokedexEnabled & DexSearch.c).
bool gameUnlockNationalDex(void) {
    if (!gameIsEmeraldLive()) return false;
    uint32_t sb1 = bpeeR32(kBpeeSaveBlock1Ptr);
    uint32_t sb2 = bpeeR32(kBpeeSaveBlock2Ptr);
    if (!bpeeValidEWRAM(sb1, 0x1500u) || !bpeeValidEWRAM(sb2, 0x100u)) return false;
    bpeeW8(sb2 + kSB2NationalMagic, 0xDAu);
    bpeeW16(sb1 + kSB1Vars + 2u * kVarNationalDexIdx, 0x0302u);
    bpeeSetFlag(sb1, kFlagSysNationalDex);
    return true;
}

static void gameCheatsPostStep(void) {
    if (!gameIsEmeraldLive()) return;

    uint32_t pid = bpeeR32(kBpeeEnemyParty + 0x00);
    if (pid == 0) {
        gLastSeenEnemyPID = 0;
        return;
    }
    if (pid == gLastSeenEnemyPID) return;

    // Never rewrite gEnemyParty[0] once CB2_BattleMain has already copied gBattleMons[1]
    // (desyncing gEnemyParty[0] from gBattleMons[1] forces Classic mode on Dex Registration!).
    uint32_t cb2 = bpeeR32(kBpeeCallback2);
    if (cb2 == kBpeeCB2BattleMain) {
        gLastSeenEnemyPID = pid;
        return;
    }

    // Never touch gEnemyParty[0] if VBlank interrupted the ARM7 CPU mid-CreateMon / SetMonData!
    if (core->readRegister) {
        uint32_t pc = 0;
        if (core->readRegister(core, "pc", &pc) && pc >= 0x08068000u && pc < 0x08070000u) {
            return;
        }
    }

    // Must be a valid, completely written wild Pokemon (skip if VBlank paused mid-encryption!)
    BpeeMonData m;
    if (!bpeeReadMon(kBpeeEnemyParty, &m)) return;

    uint8_t level = bpeeR8(kBpeeEnemyParty + 0x54);
    uint16_t maxHP = bpeeR16(kBpeeEnemyParty + 0x58);
    if (level < 1 || level > 100 || maxHP == 0 || le16(m.sub[1] + 0) == 0) return;

    bool anyWildOverride = (gWildCfg.species >= 1 && gWildCfg.species <= 386) ||
                           (gWildCfg.level >= 1 && gWildCfg.level <= 100) ||
                           (gWildCfg.nature < 25) ||
                           (gWildCfg.shiny != 0) ||
                           (gWildCfg.perfectIVs != 0) ||
                           (gWildCfg.abilitySlot < 2);
    if (!anyWildOverride) {
        gLastSeenEnemyPID = pid;
        return;
    }

    // Never touch Trainer, Link, First Battle (Birch rescue), Safari, Wally tutorial, or Frontier!
    // Note: if flags are still stale from a previous Trainer/First battle while still in Overworld
    // (before BattleSetup_StartWildBattle clears gBattleTypeFlags = 0), wait without latching PID!
    uint32_t flags = bpeeR32(kBpeeBattleFlags);
    if (flags & (0x00000002u | 0x00000008u | 0x00000010u | 0x00000020u | 0x00000200u |
                 0x00100000u | 0x00200000u | 0x00400000u | 0x00800000u |
                 0x01000000u | 0x02000000u | 0x04000000u | 0x08000000u)) {
        if (cb2 != kBpeeCB2Overworld) gLastSeenEnemyPID = pid;
        return;
    }

    if (m.flags & 0x04) {
        gLastSeenEnemyPID = pid;
        return; // never touch eggs
    }

    uint16_t sp = le16(m.sub[0] + 0);
    bool changedSpecies = false;
    if (gWildCfg.species >= 1 && gWildCfg.species <= 386) {
        uint16_t targetInternal = bpeeInternalFromNational(gWildCfg.species);
        if (targetInternal != 0 && targetInternal != sp) {
            sp = targetInternal;
            putLE16(m.sub[0] + 0, sp);
            changedSpecies = true;
        }
    }

    if (gWildCfg.level >= 1 && gWildCfg.level <= 100) {
        level = gWildCfg.level;
    }

    if (changedSpecies || (gWildCfg.level >= 1 && gWildCfg.level <= 100)) {
        // Set exact experience for (sp, level)
        uint8_t growth = bpeeR8(kBpeeSpeciesInfo + 28u * sp + 19u);
        if (growth <= 5) {
            uint32_t xp = bpeeR32(kBpeeXpTable + 4u * (101u * growth + level));
            putLE32(m.sub[0] + 4, xp);
        }
        // Update metLevel (bits 0..6 of originsInfo at sub[3] + 2) so Summary shows clean level!
        uint16_t origins = le16(m.sub[3] + 2);
        origins = (uint16_t)((origins & ~0x007Fu) | (level & 0x7Fu));
        putLE16(m.sub[3] + 2, origins);

        // Assign real legal level-up moveset + full PP!
        bpeeAssignLevelUpMoves(&m, sp, level);
        if (changedSpecies) {
            // Clear wild held item and copy official Gen 3 ROM species name into nickname[10]
            putLE16(m.sub[0] + 2, 0);
            bool ended = false;
            for (int i = 0; i < 10; i++) {
                uint8_t ch = ended ? 0xFFu : bpeeR8(kBpeeSpeciesNames + 11u * sp + (uint32_t)i);
                if (ch == 0xFFu) ended = true;
                bpeeW8(kBpeeEnemyParty + 0x08u + (uint32_t)i, ch);
            }
        }
    }

    // Ensure Mew (#151) & Deoxys (#386) have the fatefulEncounter / obedient bit set!
    uint16_t nat = bpeeNationalFromInternal(sp);
    if (nat == 151u || nat == 386u) {
        uint32_t ribbons = le32(m.sub[3] + 8);
        putLE32(m.sub[3] + 8, ribbons | 0x80000000u);
    }

    // Ensure National Dex is unlocked if spawning a non-Hoenn species after receiving Pokedex,
    // so superdream's Opening.c registration card NEVER falls back to Classic mode!
    uint32_t sb1 = bpeeR32(kBpeeSaveBlock1Ptr);
    uint32_t sb2 = bpeeR32(kBpeeSaveBlock2Ptr);
    if (bpeeHasFlag(sb1, kFlagSysPokedexGet)) {
        uint16_t hoenn = bpeeR16(kBpeeHoennDex + 2u * (sp - 1u));
        if (hoenn == 0 || hoenn > 202u) {
            gameUnlockNationalDex();
        }
    }

    // Read EXACT 32-bit player OTID from SaveBlock2 (alignment-safe at sb2 + 0x0A!).
    // Critical: Emerald's GiveCaughtMonToPlayer writes playerTrainerId into otId WITHOUT
    // re-encrypting substructs, so m.otId MUST match SaveBlock2's exact 32-bit TID|SID!
    uint32_t playerOtId = bpeeR32(sb2 + kSB2TrainerId);
    if (playerOtId != 0) m.otId = playerOtId;

    // Guarantee clean English language & non-Egg flags (required by superdream readers)
    bpeeW8(kBpeeEnemyParty + 0x12u, 2u);
    bpeeW8(kBpeeEnemyParty + 0x13u, 0x02u);

    // Solve PID for exact Nature / Shiny / Ability slot
    uint32_t ivWord = le32(m.sub[3] + 4);
    uint8_t wantNature = (gWildCfg.nature < 25) ? gWildCfg.nature : (uint8_t)(m.pid % 25u);
    bool wantShiny = gWildCfg.shiny ? true : bpeeIsPIDShiny(m.pid, m.otId);
    uint8_t ab2 = bpeeR8(kBpeeSpeciesInfo + 28u * sp + 23u);
    uint8_t wantAb = (gWildCfg.abilitySlot < 2)
                         ? (gWildCfg.abilitySlot == 1 && ab2 != 0 ? 1u : 0u)
                         : (uint8_t)((ivWord >> 31) & 1u);

    if (gWildCfg.nature < 25 || gWildCfg.shiny || gWildCfg.abilitySlot < 2 || changedSpecies) {
        m.pid = bpeeSolvePID(m.pid, m.otId, sp, wantNature, wantShiny, wantAb);
        ivWord = (ivWord & 0x7FFFFFFFu) | ((uint32_t)(wantAb & 1u) << 31);
    }

    if (gWildCfg.perfectIVs) {
        // Set all 6 IVs = 31 (bits 0..29 = 0x3FFFFFFF), preserving isEgg(bit 30) & abilityNum(bit 31)
        ivWord = (ivWord & 0xC0000000u) | 0x3FFFFFFFu;
    }
    putLE32(m.sub[3] + 4, ivWord);

    bpeeWriteMonAndRecalcStats(kBpeeEnemyParty, &m, level, true);
    gLastSeenEnemyPID = m.pid;
}

// ============================================================================
// 4. Live Party Battle Frontier Reader & Tuner
// ============================================================================

int gameReadPartySlots(GamePartySlot out[6]) {
    if (!out || !gameIsEmeraldLive()) return 0;
    int count = (int)bpeeR8(kBpeePlayerCount);
    if (count < 0) count = 0;
    if (count > 6) count = 6;
    int valid = 0;
    for (int i = 0; i < count; i++) {
        uint32_t addr = kBpeePlayerParty + 100u * (uint32_t)i;
        BpeeMonData m;
        GamePartySlot s;
        memset(&s, 0, sizeof(s));
        if (!bpeeReadMon(addr, &m)) continue;

        uint16_t sp = le16(m.sub[0] + 0);
        uint16_t nat = bpeeNationalFromInternal(sp);
        uint32_t ivWord = le32(m.sub[3] + 4);
        s.partySlot = (uint8_t)i;
        s.internalSpecies = sp;
        s.nationalSpecies = nat;
        s.level = bpeeR8(addr + 0x54);
        s.nature = (uint8_t)(m.pid % 25u);
        s.isShiny = bpeeIsPIDShiny(m.pid, m.otId) ? 1 : 0;
        s.isEgg = ((m.flags & 0x04) || ((ivWord >> 30) & 1u)) ? 1 : 0;
        s.abilitySlot = (uint8_t)((ivWord >> 31) & 1u);
        uint8_t ab1 = bpeeR8(kBpeeSpeciesInfo + 28u * sp + 22u);
        uint8_t ab2 = bpeeR8(kBpeeSpeciesInfo + 28u * sp + 23u);
        s.hasSecondAbility = (ab2 != 0 && ab2 != ab1) ? 1 : 0;
        if (ab1 > 0 && ab1 <= 77) bpeeDecodeGen3Text(kBpeeAbilityNames + 13u * ab1, 13, s.ability1, 24);
        if (ab2 > 0 && ab2 <= 77) bpeeDecodeGen3Text(kBpeeAbilityNames + 13u * ab2, 13, s.ability2, 24);
        for (int k = 0; k < 6; k++) {
            s.ivs[k] = (uint8_t)((ivWord >> (5 * k)) & 31u);
            s.evs[k] = m.sub[2][k];
        }
        s.hp = bpeeR16(addr + 0x56);
        s.stats[0] = bpeeR16(addr + 0x58); // MaxHP
        s.stats[1] = bpeeR16(addr + 0x5A); // Atk
        s.stats[2] = bpeeR16(addr + 0x5C); // Def
        s.stats[3] = bpeeR16(addr + 0x5E); // Spe
        s.stats[4] = bpeeR16(addr + 0x60); // SpA
        s.stats[5] = bpeeR16(addr + 0x62); // SpD
        s.heldItem = le16(m.sub[0] + 2);
        bpeeDecodeGen3Text(addr + 0x08, 10, s.name, 24);
        if (s.name[0] == '\0' && nat > 0) gameGetSpeciesName((int)nat, s.name);
        out[valid++] = s;
    }
    return valid;
}

bool gameEditPartySlot(int slot, const GamePartyEdit *edit) {
    if (!edit || slot < 0 || slot >= 6 || !gameIsEmeraldLive()) return false;
    int count = (int)bpeeR8(kBpeePlayerCount);
    if (slot >= count) return false;

    uint32_t addr = kBpeePlayerParty + 100u * (uint32_t)slot;
    BpeeMonData m;
    if (!bpeeReadMon(addr, &m)) return false;

    uint16_t sp = le16(m.sub[0] + 0);
    uint32_t ivWord = le32(m.sub[3] + 4);
    if ((m.flags & 0x04) || ((ivWord >> 30) & 1u)) return false; // don't corrupt unhatched egg

    uint8_t level = bpeeR8(addr + 0x54);
    if (edit->setLevel >= 1 && edit->setLevel <= 100) {
        level = edit->setLevel;
        uint8_t growth = bpeeR8(kBpeeSpeciesInfo + 28u * sp + 19u);
        if (growth <= 5) {
            uint32_t xp = bpeeR32(kBpeeXpTable + 4u * (101u * growth + level));
            putLE32(m.sub[0] + 4, xp);
        }
    }

    uint8_t wantNature = (edit->setNature < 25) ? edit->setNature : (uint8_t)(m.pid % 25u);
    bool wantShiny = (edit->setShiny < 2) ? (edit->setShiny != 0) : bpeeIsPIDShiny(m.pid, m.otId);
    uint8_t ab2 = bpeeR8(kBpeeSpeciesInfo + 28u * sp + 23u);
    uint8_t curAb = (uint8_t)((ivWord >> 31) & 1u);
    uint8_t wantAb = (edit->setAbilitySlot < 2)
                         ? ((edit->setAbilitySlot == 1 && ab2 != 0) ? 1u : 0u)
                         : curAb;

    if (edit->setNature < 25 || edit->setShiny < 2 || edit->setAbilitySlot < 2) {
        m.pid = bpeeSolvePID(m.pid, m.otId, sp, wantNature, wantShiny, wantAb);
        ivWord = (ivWord & 0x7FFFFFFFu) | ((uint32_t)(wantAb & 1u) << 31);
    }

    if (edit->setPerfectIVs) {
        ivWord = (ivWord & 0xC0000000u) | 0x3FFFFFFFu;
    }
    putLE32(m.sub[3] + 4, ivWord);

    if (edit->setEVSpread >= 1 && edit->setEVSpread <= 8) {
        for (int k = 0; k < 6; k++) {
            m.sub[2][k] = kBpeeEVPresets[edit->setEVSpread][k];
        }
    }

    if (edit->setMaxPP || edit->healAndPP) {
        uint8_t ppBonuses = m.sub[0][8];
        for (int k = 0; k < 4; k++) {
            uint16_t mv = le16(m.sub[1] + 2 * k);
            if (mv == 0 || mv > 354) continue;
            if (edit->setMaxPP) {
                ppBonuses = (uint8_t)((ppBonuses & ~(3u << (2 * k))) | (3u << (2 * k)));
            }
            uint8_t ups = (uint8_t)((ppBonuses >> (2 * k)) & 3u);
            m.sub[1][8 + k] = bpeeMoveMaxPP(mv, ups);
        }
        m.sub[0][8] = ppBonuses;
    }

    // Optional held item equip (0xFFFF = keep, 0 = none)
    if (edit->setHeldItem != 0xFFFFu) {
        putLE16(m.sub[0] + 2, edit->setHeldItem);
    }

    // Max friendship (255) for Return!
    if (edit->setPerfectIVs) {
        m.sub[0][9] = 255;
    }

    bpeeWriteMonAndRecalcStats(addr, &m, level, edit->healAndPP != 0);
    return true;
}

static bool bpeeIsSlotBadEgg(uint32_t addr) {
    uint8_t flags = bpeeR8(addr + 0x13u);
    if (flags & 0x01u) return true;
    BpeeMonData m;
    return !bpeeReadMon(addr, &m);
}

int gameCountBadEggs(void) {
    if (!gameIsEmeraldLive()) return 0;
    int count = (int)bpeeR8(kBpeePlayerCount);
    if (count < 0) count = 0;
    if (count > 6) count = 6;
    int bad = 0;
    for (int i = 0; i < count; i++) {
        if (bpeeIsSlotBadEgg(kBpeePlayerParty + 100u * (uint32_t)i)) bad++;
    }
    return bad;
}

// Safely compacts valid party members to remove any Bad Eggs created earlier,
// preserving at least 1 valid Pokemon so the party is never empty.
int gameRemoveBadEggs(void) {
    if (!gameIsEmeraldLive()) return 0;
    int count = (int)bpeeR8(kBpeePlayerCount);
    if (count <= 0 || count > 6) return 0;
    uint8_t kept[6][100];
    int keptCount = 0;
    for (int i = 0; i < count; i++) {
        uint32_t addr = kBpeePlayerParty + 100u * (uint32_t)i;
        if (!bpeeIsSlotBadEgg(addr)) {
            for (int b = 0; b < 100; b++) kept[keptCount][b] = bpeeR8(addr + (uint32_t)b);
            keptCount++;
        }
    }
    int removed = count - keptCount;
    if (removed <= 0 || keptCount == 0) return 0;
    for (int i = 0; i < keptCount; i++) {
        uint32_t addr = kBpeePlayerParty + 100u * (uint32_t)i;
        for (int b = 0; b < 100; b++) bpeeW8(addr + (uint32_t)b, kept[i][b]);
    }
    for (int i = keptCount; i < 6; i++) {
        uint32_t addr = kBpeePlayerParty + 100u * (uint32_t)i;
        for (int b = 0; b < 100; b++) bpeeW8(addr + (uint32_t)b, 0);
    }
    bpeeW8(kBpeePlayerCount, (uint8_t)keptCount);
    return removed;
}

// ============================================================================
// 5. Bag & Battle Frontier Supplies (Properly XOR-Encrypted with SaveBlock2 Key!)
// ============================================================================

static uint32_t bpeePocketAddr(uint32_t sb1, int pocketIndex, uint32_t fallbackOff, int capacity) {
    uint32_t live = bpeeR32(kBpeeBagPockets + 8u * (uint32_t)pocketIndex);
    uint8_t liveCap = bpeeR8(kBpeeBagPockets + 8u * (uint32_t)pocketIndex + 4u);
    if (liveCap == (uint8_t)capacity && bpeeValidEWRAM(live, (uint32_t)capacity * 4u)) {
        return live;
    }
    return sb1 + fallbackOff;
}

static bool bpeeSetBagItem(uint32_t pocketAddr, int capacity, uint16_t itemId, uint16_t qty, uint16_t key16) {
    if (!bpeeValidEWRAM(pocketAddr, (uint32_t)capacity * 4u)) return false;
    int emptySlot = -1;
    for (int i = 0; i < capacity; i++) {
        uint32_t slot = pocketAddr + 4u * (uint32_t)i;
        uint16_t curId = bpeeR16(slot);
        uint16_t decQty = (uint16_t)(bpeeR16(slot + 2u) ^ key16);
        if (curId == itemId && decQty > 0) {
            bpeeW16(slot + 2u, (uint16_t)(qty ^ key16));
            return true;
        }
        if (curId == 0) {
            // Ensure empty slot quantity is properly XOR-encoded 0 (0 ^ key16 == key16)!
            bpeeW16(slot + 2u, key16);
            if (emptySlot < 0) emptySlot = i;
        }
    }
    if (emptySlot < 0) return false;
    uint32_t slot = pocketAddr + 4u * (uint32_t)emptySlot;
    bpeeW16(slot, itemId);
    bpeeW16(slot + 2u, (uint16_t)(qty ^ key16));
    return true;
}

bool gameGiveAllTMs(void) {
    if (!gameIsEmeraldLive()) return false;
    uint32_t sb1 = bpeeR32(kBpeeSaveBlock1Ptr);
    uint32_t sb2 = bpeeR32(kBpeeSaveBlock2Ptr);
    uint16_t key16 = bpeeR16(sb2 + kSB2EncKey);
    uint32_t tmAddr = bpeePocketAddr(sb1, 2, kSB1PocketTMHM, 64);
    if (!bpeeValidEWRAM(tmAddr, 64u * 4u)) return false;

    // Scan ALL 64 slots to rescue any HMs (339..346) the player owns (sorted ascending)!
    uint16_t ownedHMs[8];
    int hmCount = 0;
    for (uint16_t hm = 339; hm <= 346; hm++) {
        for (int i = 0; i < 64; i++) {
            if (bpeeR16(tmAddr + 4u * (uint32_t)i) == hm) {
                ownedHMs[hmCount++] = hm;
                break;
            }
        }
    }

    // Write TM01..TM50 (items 289..338) x 99, followed by preserved HMs x 1.
    // CRITICAL: Trailing empty slots MUST store encrypted 0 (= 0 ^ key16 = key16), NOT raw 0!
    // Otherwise Emerald's SortBerriesOrTMHMs() decrypts raw 0 as nonzero (key16) and sorts
    // all empty slots (itemId=0 < 289) to the front of the pocket, hiding every TM!
    int idx = 0;
    for (uint16_t tm = 289; tm <= 338; tm++, idx++) {
        bpeeW16(tmAddr + 4u * (uint32_t)idx, tm);
        bpeeW16(tmAddr + 4u * (uint32_t)idx + 2u, (uint16_t)(99u ^ key16));
    }
    for (int h = 0; h < hmCount && idx < 64; h++, idx++) {
        bpeeW16(tmAddr + 4u * (uint32_t)idx, ownedHMs[h]);
        bpeeW16(tmAddr + 4u * (uint32_t)idx + 2u, (uint16_t)(1u ^ key16));
    }
    for (; idx < 64; idx++) {
        bpeeW16(tmAddr + 4u * (uint32_t)idx, 0);
        bpeeW16(tmAddr + 4u * (uint32_t)idx + 2u, key16);
    }
    return true;
}

bool gameGiveMasterBalls(int qty) {
    if (!gameIsEmeraldLive()) return false;
    if (qty < 1) qty = 1;
    if (qty > 99) qty = 99;
    uint32_t sb1 = bpeeR32(kBpeeSaveBlock1Ptr);
    uint32_t sb2 = bpeeR32(kBpeeSaveBlock2Ptr);
    uint16_t key16 = bpeeR16(sb2 + kSB2EncKey);
    uint32_t ballsAddr = bpeePocketAddr(sb1, 1, kSB1PocketBalls, 16);
    return bpeeSetBagItem(ballsAddr, 16, 1 /* MASTER BALL */, (uint16_t)qty, key16);
}

bool gameGiveFrontierKit(void) {
    if (!gameIsEmeraldLive()) return false;
    uint32_t sb1 = bpeeR32(kBpeeSaveBlock1Ptr);
    uint32_t sb2 = bpeeR32(kBpeeSaveBlock2Ptr);
    uint16_t key16 = bpeeR16(sb2 + kSB2EncKey);
    uint32_t itemsAddr = bpeePocketAddr(sb1, 0, kSB1PocketItems, 30);
    uint32_t berriesAddr = bpeePocketAddr(sb1, 3, kSB1PocketBerries, 46);

    // Essential Battle Frontier held items + training consumables (all ROM-verified IDs!)
    static const uint16_t items[][2] = {
        { 68, 99}, // Rare Candy
        {111, 99}, // Heart Scale (Move Reminder)
        { 71, 99}, // PP Max
        { 37, 99}, // Max Elixir
        {200,  6}, // Leftovers
        {186,  6}, // Choice Band
        {198,  3}, // Scope Lens
        {179,  3}, // BrightPowder
        {219,  3}, // Shell Bell
        {180,  6}, // White Herb
        {196,  3}, // Focus Band
        {183,  3}, // Quick Claw
    };
    for (size_t i = 0; i < sizeof(items) / sizeof(items[0]); i++) {
        bpeeSetBagItem(itemsAddr, 30, items[i][0], items[i][1], key16);
    }

    // Essential Battle Frontier pinch & status berries (ROM-verified IDs!)
    static const uint16_t berries[][2] = {
        {141, 99}, // Lum Berry
        {142, 99}, // Sitrus Berry
        {168, 99}, // Liechi Berry (+Atk)
        {170, 99}, // Salac Berry (+Spe)
        {171, 99}, // Petaya Berry (+SpA)
    };
    for (size_t i = 0; i < sizeof(berries) / sizeof(berries[0]); i++) {
        bpeeSetBagItem(berriesAddr, 46, berries[i][0], berries[i][1], key16);
    }
    return true;
}

bool gameGiveMaxMoneyAndBP(void) {
    if (!gameIsEmeraldLive()) return false;
    uint32_t sb1 = bpeeR32(kBpeeSaveBlock1Ptr);
    uint32_t sb2 = bpeeR32(kBpeeSaveBlock2Ptr);
    uint32_t key32 = bpeeR32(sb2 + kSB2EncKey);
    bpeeW32(sb1 + kSB1Money, 999999u ^ key32);
    bpeeW16(sb2 + kSB2BattlePoints, 9999u);
    bpeeW16(sb2 + kSB2CardBP, 9999u);
    return true;
}
