import LifeResetCore
import SwiftData
import SwiftUI

struct AchievementsView: View {
    @Query private var unlocked: [Achievement]

    var body: some View {
        let have = Dictionary(unlocked.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
        List {
            Section {
                Text("\(unlocked.count) of \(AchievementCatalog.all.count) unlocked. Each one comes only from activity you recorded.")
                    .secondaryText()
            }
            .listRowBackground(Color.clear)
            ForEach(AchievementCatalog.all) { item in
                let earned = have[item.id]
                HStack(spacing: 14) {
                    Image(systemName: item.icon)
                        .font(.title2)
                        .frame(width: 40, height: 40)
                        .foregroundStyle(earned == nil ? Theme.secondary : Theme.amber)
                        .background((earned == nil ? Theme.raised : Theme.amber.opacity(0.15)), in: Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title).font(.headline).foregroundStyle(earned == nil ? Theme.secondary : .primary)
                        Text(item.detail).secondaryText()
                        if let earned {
                            Text("Unlocked \(earned.unlockedAt.formatted(date: .abbreviated, time: .omitted)) · +\(earned.coins) coins")
                                .font(.caption).foregroundStyle(Theme.green)
                        } else {
                            Text("\(item.coins) coins").font(.caption).foregroundStyle(Theme.secondary)
                        }
                    }
                }
                .listRowBackground(Theme.card)
                .accessibilityElement(children: .combine)
            }
        }
        .themedForm()
        .navigationTitle("Achievements")
    }
}

struct RewardsView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Reward.cost) private var rewards: [Reward]
    @Query(sort: \RewardRedemption.date, order: .reverse) private var redemptions: [RewardRedemption]
    @Query private var transactions: [XPTransaction]
    @Query private var achievements: [Achievement]
    @State private var isAdding = false
    @State private var confirming: Reward?

    private var balance: Int {
        Coins.balance(xp: XP.total(transactions), achievementCoins: achievements.reduce(0) { $0 + $1.coins },
                      spent: redemptions.reduce(0) { $0 + $1.cost })
    }

    var body: some View {
        List {
            Section {
                HStack {
                    Image(systemName: "circle.hexagongrid.fill").foregroundStyle(Theme.amber)
                    Text("\(balance) coins").font(.title2.weight(.bold)).monospacedDigit()
                        .contentTransition(.numericText())
                }
                Text("You earn 1 coin for every 10 XP, plus coins from achievements.").secondaryText()
            }
            .listRowBackground(Theme.card)

            Section {
                if rewards.isEmpty { Text("Add rewards you'd enjoy, like a film night or a day out.").secondaryText() }
                ForEach(rewards) { reward in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(reward.title)
                            if !reward.details.isEmpty { Text(reward.details).secondaryText() }
                        }
                        Spacer()
                        Button("\(reward.cost)") { confirming = reward }
                            .buttonStyle(.borderedProminent)
                            .disabled(reward.cost > balance)
                            .accessibilityLabel("Redeem for \(reward.cost) coins")
                    }
                }
                .onDelete { offsets in
                    for index in offsets { context.delete(rewards[index]) }
                    try? context.save()
                }
            } header: {
                Text("Rewards")
            } footer: {
                Text("Keep rewards healthy: time with friends, a hobby, a planned day off. Avoid ones that mean hours of scrolling or spending you can't afford.")
            }
            .listRowBackground(Theme.card)

            if !redemptions.isEmpty {
                Section("Redeemed") {
                    ForEach(redemptions.prefix(30)) { item in
                        LabeledContent(item.title, value: "\(item.cost) · \(item.date.formatted(date: .abbreviated, time: .omitted))")
                    }
                }
                .listRowBackground(Theme.card)
            }
        }
        .themedForm()
        .navigationTitle("Reward shop")
        .toolbar { Button("Add reward", systemImage: "plus") { isAdding = true } }
        .sheet(isPresented: $isAdding) { RewardEditor() }
        .confirmationDialog("Redeem \(confirming?.title ?? "") for \(confirming?.cost ?? 0) coins?",
                            isPresented: Binding(get: { confirming != nil }, set: { if !$0 { confirming = nil } }),
                            titleVisibility: .visible, presenting: confirming) { reward in
            Button("Redeem") {
                guard reward.cost <= balance else { return }
                context.insert(RewardRedemption(title: reward.title, cost: reward.cost))
                try? context.save()
                Feedback.play(.achievement)
            }
        }
    }
}

private struct RewardEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var details = ""
    @State private var cost = 200

    var body: some View {
        NavigationStack {
            Form {
                TextField("Reward, e.g. Film night", text: $title)
                TextField("Details (optional)", text: $details)
                Stepper("Cost: \(cost) coins", value: $cost, in: 10...10000, step: 10)
            }
            .themedForm()
            .navigationTitle("New reward")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        context.insert(Reward(title: title, details: details, cost: cost))
                        try? context.save()
                        dismiss()
                    }
                    .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .presentationDetents([.medium])
    }
}
