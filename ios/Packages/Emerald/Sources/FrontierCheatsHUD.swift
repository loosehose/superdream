import SwiftUI
import UIKit

// MARK: - Persistent Cheat & Wild Config Store

struct CustomCheatCode: Codable, Identifiable, Equatable {
  var id: UUID = UUID()
  var name: String
  var lines: String
  var enabled: Bool
}

struct SavedWildConfig: Codable, Equatable {
  var species: Int = 0       // 0 = area natural, 1..386 = National Dex
  var level: Int = 0         // 0 = area natural, 1..100
  var nature: Int = 25       // 25 = random, 0..24
  var shiny: Bool = false
  var perfectIVs: Bool = false
  var abilitySlot: Int = 2   // 2 = auto, 0 = slot 1, 1 = slot 2

  var isActive: Bool {
    species > 0 || level > 0 || nature < 25 || shiny || perfectIVs || abilitySlot < 2
  }

  func toCore() -> GameWildConfig {
    GameWildConfig(
      species: UInt16(max(0, min(386, species))),
      level: UInt8(max(0, min(100, level))),
      nature: UInt8(nature >= 0 && nature < 25 ? nature : 25),
      shiny: shiny ? 1 : 0,
      perfectIVs: perfectIVs ? 1 : 0,
      abilitySlot: UInt8(abilitySlot == 0 || abilitySlot == 1 ? abilitySlot : 2)
    )
  }
}

@MainActor
final class FrontierCheatsStore: ObservableObject {
  static let shared = FrontierCheatsStore()

  @Published var wild = SavedWildConfig()
  @Published var codes: [CustomCheatCode] = []

  private var currentSlot = "emerald"
  private let wildKey = "superdream.frontier.wildConfig.v1"

  private init() {
    loadWild()
  }

  private func codesURL(for slot: String) -> URL {
    let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
      ?? FileManager.default.temporaryDirectory
    let dir = base.appendingPathComponent("Cheats", isDirectory: true)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let safe = slot.replacingOccurrences(of: "/", with: "_")
    return dir.appendingPathComponent("\(safe).json")
  }

  func loadWild() {
    if let data = UserDefaults.standard.data(forKey: wildKey),
       let decoded = try? JSONDecoder().decode(SavedWildConfig.self, from: data) {
      wild = decoded
    }
  }

  func saveAndApplyWild() {
    if let data = try? JSONEncoder().encode(wild) {
      UserDefaults.standard.set(data, forKey: wildKey)
    }
    var cfg = wild.toCore()
    gameSetWildConfig(&cfg)
  }

  func loadCodes(for slot: String) {
    currentSlot = slot
    let url = codesURL(for: slot)
    if let data = try? Data(contentsOf: url),
       let decoded = try? JSONDecoder().decode([CustomCheatCode].self, from: data) {
      codes = decoded
    } else {
      codes = []
    }
  }

  func saveAndApplyCodes() {
    let url = codesURL(for: currentSlot)
    if let data = try? JSONEncoder().encode(codes) {
      try? data.write(to: url, options: .atomic)
    }
    applyCodesToCore()
  }

  func applyCodesToCore() {
    gameClearCheats()
    for code in codes where code.enabled {
      _ = code.name.withCString { nPtr in
        code.lines.withCString { lPtr in
          gameAddCheat(nPtr, lPtr, true)
        }
      }
    }
  }

  func applyAll(for slot: String) {
    loadWild()
    loadCodes(for: slot)
    var cfg = wild.toCore()
    gameSetWildConfig(&cfg)
    applyCodesToCore()
  }
}

// MARK: - Reference Tables (Gen 3 Exact)

enum FrontierMeta {
  struct NatureInfo: Identifiable {
    let id: Int
    let name: String
    let boost: String
    let popular: Bool
  }

  // Exact Emerald gNatureStatTable order (0..24)
  static let natures: [NatureInfo] = [
    NatureInfo(id: 0,  name: "Hardy",   boost: "Neutral",      popular: false),
    NatureInfo(id: 1,  name: "Lonely",  boost: "+Atk / -Def",  popular: false),
    NatureInfo(id: 2,  name: "Brave",   boost: "+Atk / -Spe",  popular: true),
    NatureInfo(id: 3,  name: "Adamant", boost: "+Atk / -SpA",  popular: true),
    NatureInfo(id: 4,  name: "Naughty", boost: "+Atk / -SpD",  popular: true),
    NatureInfo(id: 5,  name: "Bold",    boost: "+Def / -Atk",  popular: true),
    NatureInfo(id: 6,  name: "Docile",  boost: "Neutral",      popular: false),
    NatureInfo(id: 7,  name: "Relaxed", boost: "+Def / -Spe",  popular: true),
    NatureInfo(id: 8,  name: "Impish",  boost: "+Def / -SpA",  popular: true),
    NatureInfo(id: 9,  name: "Lax",     boost: "+Def / -SpD",  popular: false),
    NatureInfo(id: 10, name: "Timid",   boost: "+Spe / -Atk",  popular: true),
    NatureInfo(id: 11, name: "Hasty",   boost: "+Spe / -Def",  popular: true),
    NatureInfo(id: 12, name: "Serious", boost: "Neutral",      popular: false),
    NatureInfo(id: 13, name: "Jolly",   boost: "+Spe / -SpA",  popular: true),
    NatureInfo(id: 14, name: "Naive",   boost: "+Spe / -SpD",  popular: true),
    NatureInfo(id: 15, name: "Modest",  boost: "+SpA / -Atk",  popular: true),
    NatureInfo(id: 16, name: "Mild",    boost: "+SpA / -Def",  popular: false),
    NatureInfo(id: 17, name: "Quiet",   boost: "+SpA / -Spe",  popular: true),
    NatureInfo(id: 18, name: "Bashful", boost: "Neutral",      popular: false),
    NatureInfo(id: 19, name: "Rash",    boost: "+SpA / -SpD",  popular: true),
    NatureInfo(id: 20, name: "Calm",    boost: "+SpD / -Atk",  popular: true),
    NatureInfo(id: 21, name: "Gentle",  boost: "+SpD / -Def",  popular: false),
    NatureInfo(id: 22, name: "Sassy",   boost: "+SpD / -Spe",  popular: true),
    NatureInfo(id: 23, name: "Careful", boost: "+SpD / -SpA",  popular: true),
    NatureInfo(id: 24, name: "Quirky",  boost: "Neutral",      popular: false),
  ]

  static func nature(_ id: Int) -> NatureInfo {
    (0..<natures.count).contains(id) ? natures[id] : natures[0]
  }

  struct EVPreset: Identifiable {
    let id: UInt8
    let title: String
    let subtitle: String
  }

  static let evPresets: [EVPreset] = [
    EVPreset(id: 1, title: "Phys Sweeper", subtitle: "4 HP · 252 Atk · 252 Spe"),
    EVPreset(id: 2, title: "Spec Sweeper", subtitle: "4 HP · 252 SpA · 252 Spe"),
    EVPreset(id: 3, title: "Phys Wall",    subtitle: "252 HP · 252 Def · 4 SpD"),
    EVPreset(id: 4, title: "Spec Wall",    subtitle: "252 HP · 4 Def · 252 SpD"),
    EVPreset(id: 5, title: "Bulky Phys",   subtitle: "252 HP · 252 Atk · 4 Spe"),
    EVPreset(id: 6, title: "Bulky Spec",   subtitle: "252 HP · 252 SpA · 4 Spe"),
    EVPreset(id: 7, title: "Mixed",        subtitle: "4 HP · 126 Atk · 128 SpA · 252 Spe"),
    EVPreset(id: 8, title: "Reset EVs",    subtitle: "0 all EVs"),
  ]

  struct HeldItemOption: Identifiable {
    let id: UInt16
    let name: String
  }

  static let heldItems: [HeldItemOption] = [
    HeldItemOption(id: 0,   name: "None"),
    HeldItemOption(id: 200, name: "Leftovers"),
    HeldItemOption(id: 186, name: "Choice Band"),
    HeldItemOption(id: 141, name: "Lum Berry"),
    HeldItemOption(id: 198, name: "Scope Lens"),
    HeldItemOption(id: 179, name: "BrightPowder"),
    HeldItemOption(id: 219, name: "Shell Bell"),
    HeldItemOption(id: 180, name: "White Herb"),
    HeldItemOption(id: 196, name: "Focus Band"),
    HeldItemOption(id: 183, name: "Quick Claw"),
    HeldItemOption(id: 142, name: "Sitrus Berry"),
    HeldItemOption(id: 168, name: "Liechi Berry"),
    HeldItemOption(id: 170, name: "Salac Berry"),
    HeldItemOption(id: 171, name: "Petaya Berry"),
  ]

  static func heldItemName(_ id: UInt16) -> String {
    if id == 0 { return "None" }
    return heldItems.first(where: { $0.id == id })?.name ?? "Item #\(id)"
  }

  // Top Battle Frontier staples + Legendaries for 1-tap quick-picking
  static let frontierFavorites: [Int] = [
    376, 381, 380, 373, 260, 350, 121, 94, 143, 242, 245, 145,
    248, 214, 227, 289, 286, 330, 282, 384, 150, 151, 385, 386
  ]

  static func speciesName(_ national: Int) -> String {
    var buf = [CChar](repeating: 0, count: 24)
    if gameGetSpeciesName(Int32(national), &buf) {
      let s = String(cString: buf)
      if !s.isEmpty { return s }
    }
    return "Pokémon #\(national)"
  }
}

// MARK: - Live Party Snapshot Model

struct LivePartyMon: Identifiable {
  let id: Int // 0..5 party slot
  let national: Int
  let name: String
  let level: Int
  let nature: Int
  let isShiny: Bool
  let isEgg: Bool
  let abilitySlot: Int
  let hasSecondAbility: Bool
  let ability1: String
  let ability2: String
  let heldItem: UInt16
  let hp: Int
  // Internal Gen 3 order: [0:HP, 1:Atk, 2:Def, 3:Spe, 4:SpA, 5:SpD]
  let ivs: [Int]
  let evs: [Int]
  let stats: [Int]

  var isPerfectIVs: Bool { ivs.allSatisfy { $0 == 31 } }
  var evTotal: Int { evs.reduce(0, +) }
  var activeAbility: String {
    if abilitySlot == 1 && hasSecondAbility && !ability2.isEmpty { return ability2 }
    return ability1.isEmpty ? "Ability \(abilitySlot + 1)" : ability1
  }

  static func readAll() -> [LivePartyMon] {
    var raw = [GamePartySlot](repeating: GamePartySlot(), count: 6)
    let count = Int(gameReadPartySlots(&raw))
    guard count > 0 else { return [] }
    return (0..<min(count, 6)).map { i in
      let r = raw[i]
      let nameStr = withUnsafeBytes(of: r.name) { ptr in
        String(cString: ptr.bindMemory(to: CChar.self).baseAddress!)
      }
      let ab1 = withUnsafeBytes(of: r.ability1) { ptr in
        String(cString: ptr.bindMemory(to: CChar.self).baseAddress!)
      }
      let ab2 = withUnsafeBytes(of: r.ability2) { ptr in
        String(cString: ptr.bindMemory(to: CChar.self).baseAddress!)
      }
      let ivArr = [Int(r.ivs.0), Int(r.ivs.1), Int(r.ivs.2), Int(r.ivs.3), Int(r.ivs.4), Int(r.ivs.5)]
      let evArr = [Int(r.evs.0), Int(r.evs.1), Int(r.evs.2), Int(r.evs.3), Int(r.evs.4), Int(r.evs.5)]
      let stArr = [Int(r.stats.0), Int(r.stats.1), Int(r.stats.2), Int(r.stats.3), Int(r.stats.4), Int(r.stats.5)]
      return LivePartyMon(
        id: Int(r.partySlot),
        national: Int(r.nationalSpecies),
        name: nameStr.isEmpty ? FrontierMeta.speciesName(Int(r.nationalSpecies)) : nameStr,
        level: Int(r.level),
        nature: Int(r.nature),
        isShiny: r.isShiny != 0,
        isEgg: r.isEgg != 0,
        abilitySlot: Int(r.abilitySlot),
        hasSecondAbility: r.hasSecondAbility != 0,
        ability1: ab1,
        ability2: ab2,
        heldItem: r.heldItem,
        hp: Int(r.hp),
        ivs: ivArr,
        evs: evArr,
        stats: stArr
      )
    }
  }
}

private func blankPartyEdit() -> GamePartyEdit {
  GamePartyEdit(
    setNature: 25,
    setShiny: 2,
    setPerfectIVs: 0,
    setEVSpread: 0,
    setLevel: 0,
    setAbilitySlot: 2,
    healAndPP: 0,
    setMaxPP: 0,
    setHeldItem: 0xFFFF
  )
}

// MARK: - Main Sheet View

struct FrontierCheatsView: View {
  let romSlot: String
  let onClose: () -> Void

  @ObservedObject private var store = FrontierCheatsStore.shared
  @State private var tab = 0
  @State private var party: [LivePartyMon] = []
  @State private var badEggCount = 0
  @State private var emeraldLive = false
  @State private var selectedSlot: Int? = nil
  @State private var wildSearch = ""
  @State private var speciesCatalog: [(id: Int, name: String)] = []
  @State private var toast: String? = nil
  @State private var showingAddCode = false
  @State private var editingCode: CustomCheatCode? = nil

  private let emeraldAccent = Color(red: 0.16, green: 0.82, blue: 0.58)
  private let goldAccent = Color(red: 1.0, green: 0.82, blue: 0.28)
  private let bgColor = Color(red: 0.04, green: 0.075, blue: 0.095)
  private let cardColor = Color(red: 0.08, green: 0.135, blue: 0.165)

  var body: some View {
    NavigationStack {
      ZStack(alignment: .bottom) {
        bgColor.ignoresSafeArea()

        VStack(spacing: 0) {
          // Segmented Bar
          Picker("Section", selection: $tab) {
            Text("Party").tag(0)
            Text("Wild").tag(1)
            Text("Supplies").tag(2)
            Text("Codes").tag(3)
          }
          .pickerStyle(.segmented)
          .padding(.horizontal, 16)
          .padding(.top, 6)
          .padding(.bottom, 10)

          // Active Wild / Live status strip
          if !emeraldLive && tab != 3 {
            HStack(spacing: 8) {
              Image(systemName: "info.circle.fill")
                .foregroundStyle(goldAccent)
              Text("Load into your Emerald save file to edit live Party & Bag.")
                .font(.caption)
                .foregroundStyle(.white.opacity(0.85))
              Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Color.white.opacity(0.08))
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
          } else if store.wild.isActive && tab != 1 {
            HStack(spacing: 6) {
              Image(systemName: "sparkles")
                .foregroundStyle(goldAccent)
              Text(wildSummaryText)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
              Spacer()
              Button("Off") {
                store.wild = SavedWildConfig()
                store.saveAndApplyWild()
                showToast("Wild Spawner reset to normal")
              }
              .font(.caption.weight(.bold))
              .foregroundStyle(goldAccent)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(emeraldAccent.opacity(0.18))
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
          }

          // Tab Content
          Group {
            switch tab {
            case 0: partyTab
            case 1: wildTab
            case 2: suppliesTab
            default: codesTab
            }
          }
        }

        // Toast Banner
        if let toast {
          Text(toast)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.black)
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .background(emeraldAccent)
            .clipShape(Capsule())
            .shadow(color: .black.opacity(0.35), radius: 8, y: 4)
            .padding(.bottom, 18)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
      }
      .navigationTitle("Frontier Lab & Cheats")
      .navigationBarTitleDisplayMode(.inline)
      .toolbarBackground(bgColor, for: .navigationBar)
      .toolbarBackground(.visible, for: .navigationBar)
      .toolbar {
        ToolbarItem(placement: .topBarLeading) {
          if tab == 3 {
            Button {
              editingCode = nil
              showingAddCode = true
            } label: {
              Image(systemName: "plus.circle.fill")
                .foregroundStyle(emeraldAccent)
            }
          }
        }
        ToolbarItem(placement: .topBarTrailing) {
          Button("Done") { onClose() }
            .font(.headline)
            .foregroundStyle(emeraldAccent)
        }
      }
    }
    .preferredColorScheme(.dark)
    .tint(emeraldAccent)
    .onAppear {
      store.loadWild()
      store.loadCodes(for: romSlot)
      refreshLive()
      loadCatalogIfNeeded()
    }
    .sheet(isPresented: $showingAddCode) {
      CheatCodeEditorSheet(initial: editingCode) { saved in
        if let idx = store.codes.firstIndex(where: { $0.id == saved.id }) {
          store.codes[idx] = saved
        } else {
          store.codes.append(saved)
        }
        store.saveAndApplyCodes()
        showToast("Cheat code saved & synced")
      }
    }
  }

  private var wildSummaryText: String {
    var parts: [String] = []
    if store.wild.shiny { parts.append("★") }
    if store.wild.species > 0 {
      parts.append("#\(store.wild.species) \(FrontierMeta.speciesName(store.wild.species))")
    } else {
      parts.append("Area Wilds")
    }
    if store.wild.level > 0 { parts.append("Lv.\(store.wild.level)") }
    if store.wild.nature < 25 { parts.append(FrontierMeta.nature(store.wild.nature).name) }
    if store.wild.perfectIVs { parts.append("31×6 IVs") }
    return "Wild: " + parts.joined(separator: " · ")
  }

  private func refreshLive() {
    emeraldLive = gameIsEmeraldLive()
    party = emeraldLive ? LivePartyMon.readAll() : []
    badEggCount = emeraldLive ? Int(gameCountBadEggs()) : 0
    if let sel = selectedSlot, !party.contains(where: { $0.id == sel }) {
      selectedSlot = nil
    }
  }

  private func loadCatalogIfNeeded() {
    guard speciesCatalog.isEmpty else { return }
    var list: [(Int, String)] = []
    list.reserveCapacity(386)
    for n in 1...386 {
      list.append((n, FrontierMeta.speciesName(n)))
    }
    speciesCatalog = list
  }

  private func showToast(_ msg: String) {
    let generator = UINotificationFeedbackGenerator()
    generator.notificationOccurred(.success)
    withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
      toast = msg
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
      if toast == msg {
        withAnimation(.easeOut(duration: 0.22)) { toast = nil }
      }
    }
  }

  private func applyPartyEdit(slot: Int, message: String, _ mutate: (inout GamePartyEdit) -> Void) {
    var edit = blankPartyEdit()
    mutate(&edit)
    if gameEditPartySlot(Int32(slot), &edit) {
      refreshLive()
      showToast(message)
    } else {
      showToast("Couldn’t edit slot (Egg or not in save)")
    }
  }

  // MARK: - Tab 1: Party Frontier Tuner

  private var partyTab: some View {
    ScrollView {
      LazyVStack(spacing: 12) {
        if badEggCount > 0 {
          HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
              .foregroundStyle(Color(red: 1.0, green: 0.42, blue: 0.42))
            VStack(alignment: .leading, spacing: 2) {
              Text("\(badEggCount) Bad Egg\(badEggCount == 1 ? "" : "s") in Party")
                .font(.caption.weight(.bold))
                .foregroundStyle(.white)
              Text("Bad Eggs block TM teaching. Tap to remove them cleanly.")
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.75))
            }
            Spacer()
            Button("Clean Up") {
              let removed = Int(gameRemoveBadEggs())
              refreshLive()
              showToast(removed > 0 ? "Removed \(removed) Bad Egg\(removed == 1 ? "" : "s")!" : "Keep at least 1 valid Pokémon first")
            }
            .font(.caption.weight(.bold))
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Color(red: 0.92, green: 0.28, blue: 0.3))
            .foregroundStyle(.white)
            .clipShape(RoundedRectangle(cornerRadius: 8))
          }
          .padding(12)
          .background(Color(red: 0.32, green: 0.08, blue: 0.1))
          .clipShape(RoundedRectangle(cornerRadius: 12))
          .overlay(
            RoundedRectangle(cornerRadius: 12)
              .stroke(Color(red: 1.0, green: 0.42, blue: 0.42).opacity(0.45), lineWidth: 1)
          )
        }
        if party.isEmpty {
          VStack(spacing: 10) {
            Image(systemName: "sparkles.rectangle.stack")
              .font(.system(size: 36))
              .foregroundStyle(emeraldAccent.opacity(0.75))
            Text("No Party Pokémon Detected")
              .font(.headline)
            Text("Load your save file and pick a starter or catch a Pokémon to tune Nature, Shiny, 31×6 IVs, and Battle Frontier EV spreads.")
              .font(.subheadline)
              .foregroundStyle(.secondary)
              .multilineTextAlignment(.center)
          }
          .padding(28)
        } else {
          // Quick Party-wide bar
          HStack(spacing: 10) {
            Button {
              for mon in party where !mon.isEgg {
                var e = blankPartyEdit()
                e.setPerfectIVs = 1
                e.healAndPP = 1
                e.setMaxPP = 1
                _ = gameEditPartySlot(Int32(mon.id), &e)
              }
              refreshLive()
              showToast("Entire party: 31×6 IVs + Full Heal + Max PP!")
            } label: {
              Label("Max All IVs & Heal", systemImage: "bolt.heart.fill")
                .font(.caption.weight(.bold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                .background(emeraldAccent.opacity(0.2))
                .foregroundStyle(emeraldAccent)
                .clipShape(RoundedRectangle(cornerRadius: 10))
            }

            Button {
              for mon in party where !mon.isEgg {
                var e = blankPartyEdit()
                e.setShiny = 1
                _ = gameEditPartySlot(Int32(mon.id), &e)
              }
              refreshLive()
              showToast("Entire party is now ★ Shiny!")
            } label: {
              Label("Shiny All", systemImage: "sparkles")
                .font(.caption.weight(.bold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                .background(goldAccent.opacity(0.18))
                .foregroundStyle(goldAccent)
                .clipShape(RoundedRectangle(cornerRadius: 10))
            }
          }

          ForEach(party) { mon in
            partyCard(mon)
          }
        }
      }
      .padding(.horizontal, 16)
      .padding(.bottom, 64)
    }
  }

  private func partyCard(_ mon: LivePartyMon) -> some View {
    let expanded = selectedSlot == mon.id
    let nat = FrontierMeta.nature(mon.nature)
    // Display order: HP(0), Atk(1), Def(2), SpA(4), SpD(5), Spe(3)
    let statOrder: [(String, Int)] = [("HP", 0), ("Atk", 1), ("Def", 2), ("SpA", 4), ("SpD", 5), ("Spe", 3)]

    return VStack(alignment: .leading, spacing: 10) {
      // Header row
      Button {
        withAnimation(.easeInOut(duration: 0.2)) {
          selectedSlot = expanded ? nil : mon.id
        }
      } label: {
        HStack(spacing: 10) {
          VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
              Text(mon.name)
                .font(.headline)
                .foregroundStyle(.white)
              if mon.isShiny {
                Image(systemName: "sparkles")
                  .font(.caption.bold())
                  .foregroundStyle(goldAccent)
              }
              Text("Lv.\(mon.level)")
                .font(.caption.weight(.bold))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Color.white.opacity(0.12))
                .clipShape(Capsule())
                .foregroundStyle(.white)
              if mon.isPerfectIVs {
                Text("31×6")
                  .font(.caption2.weight(.heavy))
                  .padding(.horizontal, 6)
                  .padding(.vertical, 2)
                  .background(emeraldAccent.opacity(0.25))
                  .foregroundStyle(emeraldAccent)
                  .clipShape(Capsule())
              }
            }
            Text("\(nat.name) (\(nat.boost)) · \(mon.activeAbility) · @\(FrontierMeta.heldItemName(mon.heldItem))")
              .font(.caption)
              .foregroundStyle(.white.opacity(0.72))
              .lineLimit(1)
          }
          Spacer()
          Image(systemName: expanded ? "chevron.up" : "chevron.down")
            .font(.caption.weight(.bold))
            .foregroundStyle(.secondary)
        }
      }
      .buttonStyle(.plain)

      // Compact Stat / IV / EV bar
      HStack(spacing: 4) {
        ForEach(statOrder, id: \.0) { label, idx in
          VStack(spacing: 2) {
            Text(label)
              .font(.system(size: 10, weight: .semibold))
              .foregroundStyle(.secondary)
            Text("\(mon.stats[idx])")
              .font(.system(size: 13, weight: .bold, design: .rounded))
              .foregroundStyle(.white)
            Text("IV \(mon.ivs[idx])")
              .font(.system(size: 9, weight: .medium))
              .foregroundStyle(mon.ivs[idx] == 31 ? emeraldAccent : .secondary)
            Text("EV \(mon.evs[idx])")
              .font(.system(size: 9, weight: .medium))
              .foregroundStyle(mon.evs[idx] > 0 ? goldAccent : .secondary.opacity(0.6))
          }
          .frame(maxWidth: .infinity)
          .padding(.vertical, 5)
          .background(Color.black.opacity(0.24))
          .clipShape(RoundedRectangle(cornerRadius: 7))
        }
      }

      if expanded && !mon.isEgg {
        Divider().overlay(Color.white.opacity(0.12))

        // 1-Tap Frontier Ready + Shiny + Perfect IVs + Heal
        HStack(spacing: 8) {
          Button {
            applyPartyEdit(slot: mon.id, message: "\(mon.name): Frontier Ready (★ 31×6 Max PP)!") { e in
              e.setShiny = 1
              e.setPerfectIVs = 1
              e.setMaxPP = 1
              e.healAndPP = 1
            }
          } label: {
            Label("Frontier Ready", systemImage: "crown.fill")
              .font(.caption.weight(.bold))
              .frame(maxWidth: .infinity)
              .padding(.vertical, 9)
              .background(emeraldAccent)
              .foregroundStyle(.black)
              .clipShape(RoundedRectangle(cornerRadius: 9))
          }

          Button {
            applyPartyEdit(slot: mon.id, message: mon.isShiny ? "\(mon.name): Normal color" : "\(mon.name): ★ Shiny!") { e in
              e.setShiny = mon.isShiny ? 0 : 1
            }
          } label: {
            Label(mon.isShiny ? "★ Shiny" : "Make Shiny", systemImage: "sparkles")
              .font(.caption.weight(.bold))
              .padding(.horizontal, 12)
              .padding(.vertical, 9)
              .background(mon.isShiny ? goldAccent.opacity(0.28) : Color.white.opacity(0.1))
              .foregroundStyle(mon.isShiny ? goldAccent : .white)
              .clipShape(RoundedRectangle(cornerRadius: 9))
          }
        }

        // Nature + Held Item Pickers
        HStack(spacing: 10) {
          Menu {
            Section("Competitive Favorites") {
              ForEach(FrontierMeta.natures.filter(\.popular)) { n in
                Button("\(n.name) (\(n.boost))") {
                  applyPartyEdit(slot: mon.id, message: "\(mon.name) → \(n.name)") { e in
                    e.setNature = UInt8(n.id)
                  }
                }
              }
            }
            Section("All Natures") {
              ForEach(FrontierMeta.natures) { n in
                Button("\(n.name) (\(n.boost))") {
                  applyPartyEdit(slot: mon.id, message: "\(mon.name) → \(n.name)") { e in
                    e.setNature = UInt8(n.id)
                  }
                }
              }
            }
          } label: {
            HStack {
              Text("Nature: \(nat.name)")
                .font(.caption.weight(.semibold))
              Spacer()
              Image(systemName: "chevron.up.chevron.down").font(.caption2)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Color.white.opacity(0.1))
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .foregroundStyle(.white)
          }

          Menu {
            ForEach(FrontierMeta.heldItems) { item in
              Button(item.name) {
                applyPartyEdit(slot: mon.id, message: "\(mon.name) holding \(item.name)") { e in
                  e.setHeldItem = item.id
                }
              }
            }
          } label: {
            HStack {
              Text("Item: \(FrontierMeta.heldItemName(mon.heldItem))")
                .font(.caption.weight(.semibold))
                .lineLimit(1)
              Spacer()
              Image(systemName: "chevron.up.chevron.down").font(.caption2)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Color.white.opacity(0.1))
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .foregroundStyle(.white)
          }
        }

        // Level Quick-Set + Ability + Heal/MaxPP
        HStack(spacing: 8) {
          ForEach([50, 100], id: \.self) { lv in
            Button("Lv.\(lv)") {
              applyPartyEdit(slot: mon.id, message: "\(mon.name) set to Lv.\(lv)") { e in
                e.setLevel = UInt8(lv)
                e.healAndPP = 1
              }
            }
            .font(.caption.weight(.bold))
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .background(mon.level == lv ? emeraldAccent.opacity(0.28) : Color.white.opacity(0.1))
            .foregroundStyle(mon.level == lv ? emeraldAccent : .white)
            .clipShape(RoundedRectangle(cornerRadius: 8))
          }

          if mon.hasSecondAbility {
            Button {
              let next = mon.abilitySlot == 0 ? 1 : 0
              let name = next == 1 ? mon.ability2 : mon.ability1
              applyPartyEdit(slot: mon.id, message: "\(mon.name) ability → \(name)") { e in
                e.setAbilitySlot = UInt8(next)
              }
            } label: {
              Label("Swap Ability", systemImage: "arrow.triangle.2.circlepath")
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(Color.white.opacity(0.1))
                .foregroundStyle(.white)
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }
          }

          Spacer()

          Button {
            applyPartyEdit(slot: mon.id, message: "\(mon.name): 31×6 IVs + Max PP + Healed") { e in
              e.setPerfectIVs = 1
              e.setMaxPP = 1
              e.healAndPP = 1
            }
          } label: {
            Text("31 IVs + PP")
              .font(.caption.weight(.bold))
              .padding(.horizontal, 10)
              .padding(.vertical, 7)
              .background(Color.white.opacity(0.12))
              .foregroundStyle(emeraldAccent)
              .clipShape(RoundedRectangle(cornerRadius: 8))
          }
        }

        // EV Spread Grid (All 100% Frontier Legal <= 510 total)
        VStack(alignment: .leading, spacing: 6) {
          Text("Battle Frontier EV Spread (Total: \(mon.evTotal)/510)")
            .font(.caption2.weight(.bold))
            .foregroundStyle(.secondary)
          LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
            ForEach(FrontierMeta.evPresets) { preset in
              Button {
                applyPartyEdit(slot: mon.id, message: "\(mon.name): \(preset.title) EVs") { e in
                  e.setEVSpread = preset.id
                  e.healAndPP = 1
                }
              } label: {
                VStack(alignment: .leading, spacing: 2) {
                  Text(preset.title)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white)
                  Text(preset.subtitle)
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.65))
                    .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 9)
                .padding(.vertical, 7)
                .background(Color.white.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 8))
              }
            }
          }
        }
      }
    }
    .padding(13)
    .background(cardColor)
    .clipShape(RoundedRectangle(cornerRadius: 14))
    .overlay(
      RoundedRectangle(cornerRadius: 14)
        .stroke(expanded ? emeraldAccent.opacity(0.55) : Color.white.opacity(0.07), lineWidth: 1)
    )
  }

  // MARK: - Tab 2: Wild Pokémon Spawner

  private var filteredSpecies: [(id: Int, name: String)] {
    let q = wildSearch.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    if q.isEmpty { return speciesCatalog }
    return speciesCatalog.filter {
      $0.name.lowercased().contains(q) || String($0.id) == q || String(format: "%03d", $0.id).contains(q)
    }
  }

  private var wildTab: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 14) {
        // Active Spawner Summary & Modifiers Card
        VStack(alignment: .leading, spacing: 12) {
          HStack {
            VStack(alignment: .leading, spacing: 2) {
              Text("Next Wild Encounter")
                .font(.caption.weight(.bold))
                .foregroundStyle(.secondary)
              Text(store.wild.isActive ? wildSummaryText : "Normal (Area Wilds)")
                .font(.headline)
                .foregroundStyle(store.wild.isActive ? emeraldAccent : .white)
            }
            Spacer()
            if store.wild.isActive {
              Button("Reset") {
                store.wild = SavedWildConfig()
                store.saveAndApplyWild()
                showToast("Wild Spawner off")
              }
              .font(.caption.weight(.bold))
              .padding(.horizontal, 10)
              .padding(.vertical, 6)
              .background(Color.white.opacity(0.1))
              .clipShape(Capsule())
            }
          }

          Toggle("Force Shiny ★", isOn: Binding(
            get: { store.wild.shiny },
            set: { store.wild.shiny = $0; store.saveAndApplyWild() }
          ))
          .tint(goldAccent)

          Toggle("Perfect 31/31/31/31/31/31 IVs", isOn: Binding(
            get: { store.wild.perfectIVs },
            set: { store.wild.perfectIVs = $0; store.saveAndApplyWild() }
          ))

          HStack {
            Text("Nature")
            Spacer()
            Picker("Nature", selection: Binding(
              get: { store.wild.nature },
              set: { store.wild.nature = $0; store.saveAndApplyWild() }
            )) {
              Text("Random").tag(25)
              ForEach(FrontierMeta.natures) { n in
                Text("\(n.name) (\(n.boost))").tag(n.id)
              }
            }
            .pickerStyle(.menu)
          }

          VStack(alignment: .leading, spacing: 6) {
            HStack {
              Text("Wild Level")
              Spacer()
              Text(store.wild.level == 0 ? "Area Natural" : "Lv. \(store.wild.level)")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(emeraldAccent)
            }
            HStack(spacing: 6) {
              ForEach([(0, "Natural"), (5, "Lv.5"), (25, "Lv.25"), (50, "Lv.50"), (100, "Lv.100")], id: \.0) { lv, lbl in
                Button(lbl) {
                  store.wild.level = lv
                  store.saveAndApplyWild()
                }
                .font(.caption.weight(.bold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .background(store.wild.level == lv ? emeraldAccent : Color.white.opacity(0.1))
                .foregroundStyle(store.wild.level == lv ? .black : .white)
                .clipShape(RoundedRectangle(cornerRadius: 8))
              }
            }
            if store.wild.level > 0 {
              Slider(value: Binding(
                get: { Double(store.wild.level) },
                set: { store.wild.level = Int($0.rounded()); store.saveAndApplyWild() }
              ), in: 1...100, step: 1)
            }
          }

          HStack {
            Text("Ability Slot")
            Spacer()
            Picker("Ability", selection: Binding(
              get: { store.wild.abilitySlot },
              set: { store.wild.abilitySlot = $0; store.saveAndApplyWild() }
            )) {
              Text("Auto").tag(2)
              Text("Slot 1").tag(0)
              Text("Slot 2").tag(1)
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 200)
          }
        }
        .padding(14)
        .background(cardColor)
        .clipShape(RoundedRectangle(cornerRadius: 14))

        // Quick Frontier Favorites Chips
        VStack(alignment: .leading, spacing: 8) {
          Text("Battle Frontier Favorites")
            .font(.caption.weight(.bold))
            .foregroundStyle(.secondary)
          ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
              Button {
                store.wild.species = 0
                store.saveAndApplyWild()
              } label: {
                Text("Area Wilds")
                  .font(.caption.weight(.bold))
                  .padding(.horizontal, 12)
                  .padding(.vertical, 8)
                  .background(store.wild.species == 0 ? emeraldAccent : cardColor)
                  .foregroundStyle(store.wild.species == 0 ? .black : .white)
                  .clipShape(Capsule())
              }
              ForEach(FrontierMeta.frontierFavorites, id: \.self) { nat in
                let selected = store.wild.species == nat
                Button {
                  store.wild.species = nat
                  store.saveAndApplyWild()
                  showToast("Next wild encounter: \(FrontierMeta.speciesName(nat))!")
                } label: {
                  Text("#\(nat) \(FrontierMeta.speciesName(nat))")
                    .font(.caption.weight(.bold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(selected ? emeraldAccent : cardColor)
                    .foregroundStyle(selected ? .black : .white)
                    .clipShape(Capsule())
                }
              }
            }
          }
        }

        // Search all 386 National Dex Pokemon
        VStack(alignment: .leading, spacing: 8) {
          HStack {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Search all 386 Pokémon (name or #)", text: $wildSearch)
              .textInputAutocapitalization(.never)
              .autocorrectionDisabled()
            if !wildSearch.isEmpty {
              Button { wildSearch = "" } label: {
                Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
              }
            }
          }
          .padding(10)
          .background(cardColor)
          .clipShape(RoundedRectangle(cornerRadius: 10))

          LazyVStack(spacing: 6) {
            ForEach(filteredSpecies, id: \.id) { entry in
              let selected = store.wild.species == entry.id
              Button {
                store.wild.species = selected ? 0 : entry.id
                store.saveAndApplyWild()
                if !selected {
                  showToast("Wild Spawner → #\(entry.id) \(entry.name)")
                }
              } label: {
                HStack {
                  Text(String(format: "#%03d", entry.id))
                    .font(.caption.monospacedDigit().weight(.bold))
                    .foregroundStyle(selected ? .black.opacity(0.7) : .secondary)
                    .frame(width: 42, alignment: .leading)
                  Text(entry.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(selected ? .black : .white)
                  Spacer()
                  if selected {
                    Image(systemName: "checkmark.circle.fill")
                      .foregroundStyle(.black)
                  }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(selected ? emeraldAccent : cardColor)
                .clipShape(RoundedRectangle(cornerRadius: 10))
              }
            }
          }
        }
      }
      .padding(.horizontal, 16)
      .padding(.bottom, 64)
    }
  }

  // MARK: - Tab 3: Supplies & Battle Frontier Bag

  private var suppliesTab: some View {
    ScrollView {
      VStack(spacing: 12) {
        supplyButton(
          icon: "crown.fill",
          tint: goldAccent,
          title: "Grant Complete Battle Frontier Bundle",
          subtitle: "All 50 TMs ×99 + 99 Master Balls + Held Items & Berries + $999,999 + 9,999 BP"
        ) {
          let ok1 = gameGiveAllTMs()
          let ok2 = gameGiveMasterBalls(99)
          let ok3 = gameGiveFrontierKit()
          let ok4 = gameGiveMaxMoneyAndBP()
          if ok1 || ok2 || ok3 || ok4 {
            showToast("Full Battle Frontier Bundle added to Bag!")
          } else {
            showToast("Load into your Emerald save first")
          }
        }

        supplyButton(
          icon: "opticaldisc.fill",
          tint: emeraldAccent,
          title: "All 50 TMs (TM01 – TM50 × 99)",
          subtitle: "Fills TM/HM pocket with 99 of every TM while preserving your HMs. Close & reopen Bag if open."
        ) {
          showToast(gameGiveAllTMs() ? "Added TM01–TM50 × 99! (Reopen Bag if open)" : "Load into your Emerald save first")
        }

        supplyButton(
          icon: "globe.americas.fill",
          tint: Color(red: 0.36, green: 0.88, blue: 0.96),
          title: "Unlock National Pokédex (All 386)",
          subtitle: "Enables Kanto/Johto registrations in 3D Enhanced mode (also auto-enabled when spawning non-Hoenn Pokémon)."
        ) {
          showToast(gameUnlockNationalDex() ? "National Pokédex unlocked (all 386)!" : "Load into your Emerald save first")
        }

        supplyButton(
          icon: "circle.inset.filled",
          tint: Color(red: 0.72, green: 0.44, blue: 1.0),
          title: "99× Master Balls",
          subtitle: "100% catch rate for any spawned wild Pokémon or Legendary."
        ) {
          showToast(gameGiveMasterBalls(99) ? "Added 99× Master Balls!" : "Load into your Emerald save first")
        }

        supplyButton(
          icon: "bag.fill",
          tint: Color(red: 0.32, green: 0.76, blue: 1.0),
          title: "Battle Frontier Held Items & Berries",
          subtitle: "Leftovers ×6, Choice Band ×6, Scope Lens, BrightPowder, Shell Bell, White Herb, Focus Band, Quick Claw, Rare Candy ×99, Heart Scale ×99, PP Max ×99, Max Elixir ×99, Lum/Sitrus/Liechi/Salac/Petaya Berries ×99."
        ) {
          showToast(gameGiveFrontierKit() ? "Battle Frontier Kit added!" : "Load into your Emerald save first")
        }

        supplyButton(
          icon: "banknote.fill",
          tint: Color(red: 0.98, green: 0.62, blue: 0.28),
          title: "Max Money ($999,999) & 9,999 BP",
          subtitle: "Instant Battle Points for Battle Frontier Move Tutors & Prize Exchange."
        ) {
          showToast(gameGiveMaxMoneyAndBP() ? "Set $999,999 + 9,999 BP!" : "Load into your Emerald save first")
        }
      }
      .padding(.horizontal, 16)
      .padding(.bottom, 64)
    }
  }

  private func supplyButton(
    icon: String, tint: Color, title: String, subtitle: String, action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      HStack(alignment: .top, spacing: 12) {
        Image(systemName: icon)
          .font(.title3.weight(.bold))
          .foregroundStyle(tint)
          .frame(width: 34, height: 34)
          .background(tint.opacity(0.16))
          .clipShape(RoundedRectangle(cornerRadius: 9))
        VStack(alignment: .leading, spacing: 4) {
          Text(title)
            .font(.subheadline.weight(.bold))
            .foregroundStyle(.white)
            .multilineTextAlignment(.leading)
          Text(subtitle)
            .font(.caption)
            .foregroundStyle(.white.opacity(0.7))
            .multilineTextAlignment(.leading)
        }
        Spacer(minLength: 4)
        Image(systemName: "plus.circle.fill")
          .font(.title3)
          .foregroundStyle(tint)
      }
      .padding(14)
      .background(cardColor)
      .clipShape(RoundedRectangle(cornerRadius: 14))
      .overlay(
        RoundedRectangle(cornerRadius: 14)
          .stroke(Color.white.opacity(0.08), lineWidth: 1)
      )
    }
    .buttonStyle(.plain)
  }

  // MARK: - Tab 4: Native mGBA Custom Cheat Codes

  private var codesTab: some View {
    VStack(spacing: 0) {
      if store.codes.isEmpty {
        VStack(spacing: 12) {
          Spacer()
          Image(systemName: "terminal.fill")
            .font(.system(size: 36))
            .foregroundStyle(emeraldAccent.opacity(0.8))
          Text("Custom Cheat Codes")
            .font(.headline)
          Text("Paste GameShark, Action Replay, CodeBreaker, or Raw GBA codes. mGBA auto-detects the format and applies enabled codes live.")
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 24)
          Button {
            editingCode = nil
            showingAddCode = true
          } label: {
            Label("Add Cheat Code", systemImage: "plus")
              .font(.subheadline.weight(.bold))
              .padding(.horizontal, 18)
              .padding(.vertical, 10)
              .background(emeraldAccent)
              .foregroundStyle(.black)
              .clipShape(Capsule())
          }
          Spacer()
        }
      } else {
        List {
          ForEach($store.codes) { $code in
            HStack {
              VStack(alignment: .leading, spacing: 3) {
                Text(code.name)
                  .font(.subheadline.weight(.bold))
                  .foregroundStyle(.white)
                Text(code.lines.replacingOccurrences(of: "\n", with: " · "))
                  .font(.caption.monospaced())
                  .foregroundStyle(.secondary)
                  .lineLimit(1)
              }
              .contentShape(Rectangle())
              .onTapGesture {
                editingCode = code
                showingAddCode = true
              }
              Spacer()
              Toggle("", isOn: Binding(
                get: { code.enabled },
                set: { val in
                  code.enabled = val
                  store.saveAndApplyCodes()
                  showToast(val ? "\(code.name) enabled" : "\(code.name) disabled")
                }
              ))
              .labelsHidden()
            }
            .listRowBackground(cardColor)
          }
          .onDelete { offsets in
            store.codes.remove(atOffsets: offsets)
            store.saveAndApplyCodes()
          }
        }
        .scrollContentBackground(.hidden)
      }
    }
  }
}

private struct CheatCodeEditorSheet: View {
  let initial: CustomCheatCode?
  let onSave: (CustomCheatCode) -> Void

  @Environment(\.dismiss) private var dismiss
  @State private var name: String
  @State private var lines: String
  @State private var enabled: Bool

  init(initial: CustomCheatCode?, onSave: @escaping (CustomCheatCode) -> Void) {
    self.initial = initial
    self.onSave = onSave
    _name = State(initialValue: initial?.name ?? "")
    _lines = State(initialValue: initial?.lines ?? "")
    _enabled = State(initialValue: initial?.enabled ?? true)
  }

  var body: some View {
    NavigationStack {
      Form {
        Section("Cheat Name") {
          TextField("e.g. Walk Through Walls", text: $name)
        }
        Section {
          TextEditor(text: $lines)
            .font(.system(.body, design: .monospaced))
            .frame(minHeight: 140)
            .textInputAutocapitalization(.characters)
            .autocorrectionDisabled()
        } header: {
          Text("Codes (1 per line)")
        } footer: {
          Text("Supports GameShark v1/v3, Action Replay v1/v3 (XXXXXXXX YYYYYYYY), CodeBreaker (XXXXXXXX YYYY), and Raw GBA codes.")
        }
        Section {
          Toggle("Enabled Immediately", isOn: $enabled)
        }
      }
      .navigationTitle(initial == nil ? "Add Cheat Code" : "Edit Cheat Code")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("Save") {
            let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
            let trimmedLines = lines.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedLines.isEmpty else { return }
            let result = CustomCheatCode(
              id: initial?.id ?? UUID(),
              name: trimmedName.isEmpty ? "Custom Cheat" : trimmedName,
              lines: trimmedLines,
              enabled: enabled
            )
            onSave(result)
            dismiss()
          }
          .disabled(lines.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
      }
    }
    .preferredColorScheme(.dark)
  }
}
