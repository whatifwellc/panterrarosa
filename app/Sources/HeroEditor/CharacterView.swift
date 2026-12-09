import SwiftUI

struct CharacterView: View {
    @Bindable var document: HeroDocument
    @State private var keepLifeManaInStep = true
    @State private var spellToSet = 1
    @State private var allSpellsLevel = 15

    private var engine: Engine { Engine.shared }
    private var cls: ClassInfo? { engine.classes.first { $0.id == document.hero.heroClass } }
    private var unlocked: Bool { document.unlocked }

    var body: some View {
        ScrollView {
            Grid(alignment: .topLeading, horizontalSpacing: 16, verticalSpacing: 16) {
                GridRow {
                    nameBox
                    classBox
                }
                GridRow {
                    statsBox.gridCellColumns(2)
                }
                GridRow {
                    levelBox
                    lifeManaBox
                }
                GridRow {
                    goldBox
                    nowBox
                }
                GridRow {
                    spellsBox.gridCellColumns(2)
                }
            }
            .padding()
        }
    }

    // MARK: Name / class

    private var nameBox: some View {
        GroupBox("Name Change") {
            VStack(alignment: .leading) {
                TextField("Name", text: Binding(get: { document.hero.name }, set: { document.hero.name = $0 }))
                    .textFieldStyle(.roundedBorder)
                Text("Up to 31 characters. Ears dropped by this hero carry this name.")
                    .font(.caption).foregroundStyle(.secondary)
                if unlocked {
                    Button("Blank Name") { document.hero.name = "" }
                        .help("The hero list and multiplayer chat need a name: unlocked mode only.")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var classBox: some View {
        GroupBox("Character Class") {
            VStack(alignment: .leading) {
                Picker("Class", selection: Binding(get: { document.hero.heroClass }, set: { changeClass($0) })) {
                    ForEach(engine.classes) { c in Text(c.name).tag(c.id) }
                }
                .disabled(!unlocked)
                Text(unlocked ? "Stats are re-clamped to the new class's maximums, and life and mana are recalculated."
                              : "Changing class is an unlocked-mode edit.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func changeClass(_ id: Int) {
        var h = document.hero
        h.heroClass = id
        if let c = engine.classes.first(where: { $0.id == id }) {
            h.baseStr = min(h.baseStr, c.max.str)
            h.baseMag = min(h.baseMag, c.max.mag)
            h.baseDex = min(h.baseDex, c.max.dex)
            h.baseVit = min(h.baseVit, c.max.vit)
        }
        h.recomputeLifeAndMana()
        document.hero = h
    }

    // MARK: Stats

    private var statsBox: some View {
        GroupBox("Character Stats") {
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 8) {
                GridRow {
                    Text("")
                    Text("Base").font(.caption).foregroundStyle(.secondary)
                    Text("Class max").font(.caption).foregroundStyle(.secondary)
                    Text("Now (with items)").font(.caption).foregroundStyle(.secondary)
                    Text("")
                }
                statRow("Strength", \.baseStr, max: cls?.max.str ?? 255, now: document.derived?.str)
                statRow("Magic", \.baseMag, max: cls?.max.mag ?? 255, now: document.derived?.mag, affectsMana: true)
                statRow("Dexterity", \.baseDex, max: cls?.max.dex ?? 255, now: document.derived?.dex)
                statRow("Vitality", \.baseVit, max: cls?.max.vit ?? 255, now: document.derived?.vit, affectsLife: true)
                GridRow {
                    Text("Unspent points")
                    Stepper(value: Binding(get: { document.hero.statPoints }, set: { document.hero.statPoints = $0 }), in: 0...255) {
                        Text("\(document.hero.statPoints)").monospacedDigit().frame(width: 40, alignment: .trailing)
                    }
                    Text("")
                    Text("")
                    Button("Max all") { maxAll() }
                }
            }
        }
    }

    private func statRow(_ label: String, _ key: WritableKeyPath<Hero, Int>, max: Int, now: Int?,
                         affectsLife: Bool = false, affectsMana: Bool = false) -> some View {
        let limit = unlocked ? 255 : max
        return GridRow {
            Text(label)
            Stepper(value: Binding(get: { document.hero[keyPath: key] },
                                   set: { v in
                                       var h = document.hero
                                       h[keyPath: key] = Swift.min(v, limit)
                                       if keepLifeManaInStep && (affectsLife || affectsMana) { h.recomputeLifeAndMana() }
                                       document.hero = h
                                   }),
                    in: 0...limit) {
                TextField("", value: Binding(get: { document.hero[keyPath: key] },
                                             set: { document.hero[keyPath: key] = Swift.min(Swift.max($0, 0), limit) }),
                          format: .number)
                    .frame(width: 50).multilineTextAlignment(.trailing)
            }
            Text("\(max)").foregroundStyle(.secondary).monospacedDigit()
            Text(now.map(String.init) ?? "–").monospacedDigit()
            Button("Max") {
                var h = document.hero
                h[keyPath: key] = max
                if keepLifeManaInStep && (affectsLife || affectsMana) { h.recomputeLifeAndMana() }
                document.hero = h
            }
        }
    }

    private func maxAll() {
        guard let c = cls else { return }
        var h = document.hero
        h.baseStr = c.max.str
        h.baseMag = c.max.mag
        h.baseDex = c.max.dex
        h.baseVit = c.max.vit
        if keepLifeManaInStep { h.recomputeLifeAndMana() }
        document.hero = h
    }

    // MARK: Level / life / mana

    private var levelBox: some View {
        GroupBox("Level and Experience") {
            VStack(alignment: .leading, spacing: 8) {
                Stepper(value: Binding(get: { document.hero.level }, set: { setLevel($0) }), in: 1...engine.maxLevel) {
                    Text("Level \(document.hero.level)").monospacedDigit()
                }
                LabeledContent("Experience") {
                    TextField("", value: Binding(get: { Int(document.hero.experience) },
                                                 set: { document.hero.experience = UInt32(clamping: $0) }), format: .number)
                        .frame(width: 120).multilineTextAlignment(.trailing)
                }
                let next = engine.expForLevel(document.hero.level)
                Text("Next level at \(next.formatted()) experience.").font(.caption).foregroundStyle(.secondary)
                HStack {
                    Button("Experience to next level") {
                        // The original's "Change experience points to next level": one point short of levelling up.
                        document.hero.experience = next > 0 ? next - 1 : next
                    }
                    Button("Level Up") { setLevel(min(document.hero.level + 1, engine.maxLevel)) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// Level and experience move together: ValidatePlayer caps experience at the level's threshold.
    private func setLevel(_ level: Int) {
        var h = document.hero
        let gained = level - h.level
        h.level = level
        let floor = level > 1 ? engine.expForLevel(level - 1) : 0
        let ceiling = engine.expForLevel(level)
        if h.experience < floor || h.experience >= ceiling { h.experience = floor }
        if gained > 0 { h.statPoints = min(255, h.statPoints + 5 * gained) } // NextPlrLevel grants 5 points per level
        if keepLifeManaInStep { h.recomputeLifeAndMana() }
        document.hero = h
    }

    private var lifeManaBox: some View {
        GroupBox("Life and Mana (base)") {
            VStack(alignment: .leading, spacing: 8) {
                Toggle("Keep in step with level, Vitality and Magic", isOn: $keepLifeManaInStep)
                LabeledContent("Max life") { Text(String(format: "%.0f", document.hero.maxLife)).monospacedDigit() }
                LabeledContent("Max mana") { Text(String(format: "%.0f", document.hero.maxMana)).monospacedDigit() }
                if let d = document.derived {
                    LabeledContent("With items") {
                        Text(String(format: "%.0f life · %.0f mana", d.life, d.mana)).monospacedDigit()
                    }
                }
                HStack {
                    Button("Recalculate from formula") { var h = document.hero; h.recomputeLifeAndMana(); document.hero = h }
                    if unlocked {
                        Button("Double (unlocked)") {
                            var h = document.hero
                            h.raw.max_hp_base_raw *= 2; h.raw.hp_base_raw = h.raw.max_hp_base_raw
                            h.raw.max_mana_base_raw *= 2; h.raw.mana_base_raw = h.raw.max_mana_base_raw
                            document.hero = h
                        }
                        .help("Loads in single player. Co-op players will refuse a hero above the formula.")
                    }
                }
                Text("Base values follow the class formula (adjLife + lvlLife·level + chrLife·Vit). Co-op players reject anything higher.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: Gold / derived

    private var goldBox: some View {
        GroupBox("Gold") {
            VStack(alignment: .leading, spacing: 8) {
                LabeledContent("In inventory") { Text(document.hero.goldInPiles.formatted()).monospacedDigit() }
                Button("Change all empty slots to 5000 gold") {
                    var h = document.hero
                    let n = h.fillEmptyCellsWithGold()
                    document.hero = h
                    document.lastMessage = "Added \(n) piles of 5000 gold."
                }
                Text("The game counts gold from the piles in your inventory (max 5000 a pile), so gold is edited as piles. For more, set the stash gold on the Special tab: shops spend it too.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var nowBox: some View {
        GroupBox("Now (computed by the game)") {
            if let d = document.derived {
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 4) {
                    GridRow { Text("Armor class"); Text("\(d.raw.armor)").monospacedDigit() }
                    GridRow { Text("To hit"); Text("\(d.raw.to_hit)%").monospacedDigit() }
                    GridRow { Text("Weapon damage"); Text("\(d.raw.min_dam)–\(d.raw.max_dam)").monospacedDigit() }
                    GridRow { Text("Resist fire / lightning / magic")
                        Text("\(d.raw.resist_fire)% / \(d.raw.resist_light)% / \(d.raw.resist_magic)%").monospacedDigit() }
                }
                Text("These come from equipment. Change them with the Item Forge (resists cap at 75%).")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Text("–")
            }
        }
    }

    // MARK: Spells

    private var learnable: [SpellInfo] {
        engine.spells.filter { $0.learnable && (document.hero.isHellfire || !["Apocalypse", "Nova"].contains($0.name)) }
    }

    private var spellsBox: some View {
        GroupBox("Spells") {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Button("Learn all spells") {
                        var h = document.hero
                        for s in learnable {
                            h.setKnows(s.id, true)
                            var lv = h.spellLevels
                            if lv[s.id] == 0 { lv[s.id] = 1 }
                            h.spellLevels = lv
                        }
                        document.hero = h
                    }
                    Divider().frame(height: 18)
                    Text("Edit all spells to level")
                    Stepper(value: $allSpellsLevel, in: 0...(unlocked ? 255 : 15)) { Text("\(allSpellsLevel)").monospacedDigit() }
                    Button("Apply") {
                        var h = document.hero
                        var lv = h.spellLevels
                        for s in learnable where h.knowsSpell(s.id) { lv[s.id] = UInt8(allSpellsLevel) }
                        h.spellLevels = lv
                        document.hero = h
                    }
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), alignment: .leading)], alignment: .leading, spacing: 6) {
                    ForEach(learnable) { s in spellRow(s) }
                }
                Text("Spell levels above 15 are capped by the game (unlocked mode lets you try).")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func spellRow(_ s: SpellInfo) -> some View {
        HStack {
            Toggle(s.name, isOn: Binding(get: { document.hero.knowsSpell(s.id) },
                                         set: { on in var h = document.hero; h.setKnows(s.id, on); document.hero = h }))
                .frame(width: 140, alignment: .leading)
            Stepper(value: Binding(get: { Int(document.hero.spellLevels[s.id]) },
                                   set: { v in var h = document.hero; var lv = h.spellLevels; lv[s.id] = UInt8(clamping: v); h.spellLevels = lv; document.hero = h }),
                    in: 0...(unlocked ? 255 : 15)) {
                Text("\(document.hero.spellLevels[s.id])").monospacedDigit().frame(width: 28, alignment: .trailing)
            }
        }
    }
}
