import Charts
import LifeResetCore
import SwiftData
import SwiftUI

struct BusinessView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Business.name) private var businesses: [Business]
    @Query(sort: \Project.deadline) private var projects: [Project]
    @State private var isAddingActivity = false

    var body: some View {
        NavigationStack {
            Page {
                if businesses.isEmpty {
                    Card {
                        Text("Add your business to plan its work alongside study.").secondaryText()
                        PrimaryButton("Add a business", icon: "plus") { addBusiness() }
                    }
                }
                ForEach(businesses) { business in
                    NavigationLink { BusinessDetail(business: business) } label: { BusinessSummary(business: business) }
                        .buttonStyle(.plain)
                }
                dueCard
                let open = projects.filter { $0.kind == .business && !$0.isDone }
                if !open.isEmpty {
                    Card("Business projects") {
                        ForEach(open) { project in
                            NavigationLink { ProjectDetail(project: project) } label: { ProjectRow(project: project) }
                                .buttonStyle(.plain)
                        }
                    }
                }
            }
            .navigationTitle("Business")
            .toolbar {
                Menu("Add", systemImage: "plus") {
                    Button("Activity", systemImage: "checklist") { isAddingActivity = true }
                        .disabled(businesses.isEmpty)
                    Button("Business", systemImage: "briefcase") { addBusiness() }
                }
            }
            .sheet(isPresented: $isAddingActivity) { ActivityEditor(business: businesses.first) }
        }
    }

    private var dueCard: some View {
        let soon = Date.now.startOfDay.adding(days: 2)
        let due = businesses.flatMap { $0.openActivities }.filter { ($0.due ?? .distantFuture) < soon }
        let followUps = businesses.flatMap { $0.customers }.filter { ($0.nextFollowUp ?? .distantFuture) < soon }
        return Card("Due today and tomorrow") {
            if due.isEmpty && followUps.isEmpty { Text("Nothing due.").secondaryText() }
            ForEach(due) { ActivityRow(activity: $0) }
            ForEach(followUps) { customer in
                Label("Follow up with \(customer.name), \((customer.nextFollowUp ?? .now).dueText)",
                      systemImage: "person.crop.circle.badge.checkmark")
            }
        }
    }

    private func addBusiness() {
        let business = Business(name: "New business")
        context.insert(business)
        try? context.save()
    }
}

private struct BusinessSummary: View {
    var business: Business

    var body: some View {
        let monthStart = Date.now.startOfMonth
        let month = business.revenue.filter { $0.date >= monthStart }
        let monthDone = business.activities.filter { ($0.doneAt ?? .distantPast) >= monthStart }.count
        Card {
            HStack {
                Text(business.name).font(.headline)
                Spacer()
                Text(business.stage).secondaryText()
                Image(systemName: "chevron.right").font(.footnote).foregroundStyle(Theme.secondary)
            }
            if !business.objective.isEmpty { Text(business.objective).secondaryText().lineLimit(2) }
            HStack {
                stat("\(business.openActivities.count)", "open")
                stat("\(monthDone)", "done this month")
                stat(month.isEmpty ? "–" : money(month.reduce(0) { $0 + $1.amount }, business.currency), "revenue this month")
            }
        }
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
            Text(label).font(.caption2).foregroundStyle(Theme.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

func money(_ amount: Double, _ currency: String) -> String {
    "\(currency) \(amount.formatted(.number.precision(.fractionLength(0))))"
}

struct ActivityRow: View {
    @Environment(\.modelContext) private var context
    var activity: BusinessActivity

    var body: some View {
        HStack(spacing: 10) {
            Button {
                TaskActions.setActivity(activity, done: !activity.isDone, in: context)
            } label: {
                Image(systemName: activity.isDone ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(activity.isDone ? Theme.green : Theme.secondary)
                    .frame(width: 32, height: 36)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(activity.isDone ? "Mark \(activity.title) as not done" : "Mark \(activity.title) as done")
            VStack(alignment: .leading, spacing: 2) {
                Label(activity.title, systemImage: activity.kind.icon)
                Text([activity.kind.label, activity.due?.dueText, activity.customerName.isEmpty ? nil : activity.customerName,
                      DayTime.duration(activity.minutes)].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(!activity.isDone && (activity.due ?? .distantFuture) < Date.now.startOfDay ? Theme.amber : Theme.secondary)
            }
            Spacer(minLength: 0)
        }
    }
}

// MARK: - Detail

struct BusinessDetail: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Bindable var business: Business
    @State private var section = 0
    @State private var isAddingActivity = false
    @State private var isAddingCustomer = false
    @State private var isAddingRevenue = false
    @State private var isConfirmingDelete = false

    var body: some View {
        List {
            Section {
                Picker("Section", selection: $section) {
                    Text("Work").tag(0)
                    Text("Customers").tag(1)
                    Text("Revenue").tag(2)
                    Text("Details").tag(3)
                }
                .pickerStyle(.segmented)
            }
            .listRowBackground(Color.clear)

            switch section {
            case 0: work
            case 1: customers
            case 2: RevenueSection(business: business, isAdding: $isAddingRevenue)
            default: details
            }
        }
        .themedForm()
        .navigationTitle(business.name)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $isAddingActivity) { ActivityEditor(business: business) }
        .sheet(isPresented: $isAddingCustomer) { CustomerEditor(business: business) }
        .sheet(isPresented: $isAddingRevenue) { RevenueEditor(business: business) }
        .confirmationDialog("Delete \(business.name) with all its activities, customers and revenue?",
                            isPresented: $isConfirmingDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                context.delete(business)
                try? context.save()
                dismiss()
            }
        }
    }

    @ViewBuilder private var work: some View {
        Section {
            ForEach(business.openActivities) { ActivityRow(activity: $0) }
                .onDelete { offsets in
                    let items = business.openActivities
                    for index in offsets { context.delete(items[index]) }
                    try? context.save()
                }
            Button("Add an activity", systemImage: "plus") { isAddingActivity = true }
        } header: {
            Text("To do")
        } footer: {
            Text("Activities due today or tomorrow are offered in your evening plan.")
        }
        .listRowBackground(Theme.card)

        let done = business.activities.filter { $0.isDone }.sorted { ($0.doneAt ?? .distantPast) > ($1.doneAt ?? .distantPast) }
        if !done.isEmpty {
            Section("Analytics, last 30 days") { analytics(done: done) }.listRowBackground(Theme.card)
            Section("Done") {
                ForEach(done.prefix(30)) { ActivityRow(activity: $0) }
            }
            .listRowBackground(Theme.card)
        }
    }

    @ViewBuilder private func analytics(done: [BusinessActivity]) -> some View {
        let from = Date.now.startOfDay.adding(days: -29)
        let recent = done.filter { ($0.doneAt ?? .distantPast) >= from }
        let created = business.activities.filter { $0.createdAt >= from }.count
        LabeledContent("Completed", value: "\(recent.count)\(created > 0 ? " (\(created) added)" : "")")
        ForEach(ActivityKind.allCases) { kind in
            let count = recent.filter { $0.kind == kind }.count
            if count > 0 { LabeledContent(kind.label, value: "\(count)") }
        }
        LabeledContent("Time spent", value: DayTime.duration(recent.reduce(0) { $0 + $1.minutes }))
    }

    @ViewBuilder private var customers: some View {
        Section {
            if business.customers.isEmpty { Text("No customers yet.").secondaryText() }
            ForEach(business.customers.sorted { $0.name < $1.name }) { customer in
                NavigationLink { CustomerDetail(customer: customer) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(customer.name)
                        if let date = customer.nextFollowUp {
                            Text("Follow up \(date.dueText)").font(.caption)
                                .foregroundStyle(date < Date.now.startOfDay ? Theme.amber : Theme.secondary)
                        }
                    }
                }
            }
            .onDelete { offsets in
                let items = business.customers.sorted { $0.name < $1.name }
                for index in offsets { context.delete(items[index]) }
                try? context.save()
            }
            Button("Add a customer", systemImage: "plus") { isAddingCustomer = true }
        } footer: {
            Text("Customer details stay on this iPhone.")
        }
        .listRowBackground(Theme.card)
    }

    @ViewBuilder private var details: some View {
        Section {
            TextField("Name", text: $business.name)
            TextField("Category, e.g. clothing, design", text: $business.category)
            TextField("Description", text: $business.details, axis: .vertical)
            TextField("Products or services", text: $business.offer, axis: .vertical)
            Picker("Stage", selection: $business.stage) {
                ForEach(["Idea", "Starting", "First customers", "Growing", "Established"], id: \.self) { Text($0).tag($0) }
            }
            Stepper("Time each week: \(business.weeklyHours) h", value: $business.weeklyHours, in: 0...40)
            TextField("Currency", text: $business.currency)
        }
        .listRowBackground(Theme.card)
        Section("Goals and notes") {
            TextField("Main goal", text: $business.objective, axis: .vertical)
            TextField("This month's target", text: $business.monthlyTarget)
            TextField("Notes", text: $business.notes, axis: .vertical)
        }
        .listRowBackground(Theme.card)
        Section {
            Button("Delete business", role: .destructive) { isConfirmingDelete = true }
        }
        .listRowBackground(Theme.card)
    }
}

private struct MonthAmount: Identifiable {
    var month: Date
    var amount: Double
    var sales: Int
    var id: Date { month }
}

private struct RevenueSection: View {
    @Environment(\.modelContext) private var context
    var business: Business
    @Binding var isAdding: Bool

    var body: some View {
        let entries = business.revenue.sorted { $0.date > $1.date }
        let thisMonth = Date.now.startOfMonth
        let months = (0..<6).reversed().map { index -> Date in
            Calendar.current.date(byAdding: .month, value: -index, to: thisMonth) ?? thisMonth
        }
        let points = months.map { start -> MonthAmount in
            let end = Calendar.current.date(byAdding: .month, value: 1, to: start) ?? start
            let items = entries.filter { $0.date >= start && $0.date < end }
            return MonthAmount(month: start, amount: items.reduce(0) { $0 + $1.amount }, sales: items.reduce(0) { $0 + $1.sales })
        }
        Section {
            if entries.isEmpty {
                Text("Record sales as they happen to see trends. Nothing is estimated.").secondaryText()
            } else {
                Chart(points) { BarMark(x: .value("Month", $0.month, unit: .month), y: .value("Revenue", $0.amount)).foregroundStyle(Theme.amber) }
                    .frame(height: 160)
                LabeledContent("This month", value: money(points.last?.amount ?? 0, business.currency))
                LabeledContent("Sales this month", value: "\(points.last?.sales ?? 0)")
            }
            Button("Record revenue", systemImage: "plus") { isAdding = true }
        } header: {
            Text("Revenue, last 6 months")
        }
        .listRowBackground(Theme.card)
        if !entries.isEmpty {
            Section("Entries") {
                ForEach(entries.prefix(50)) { entry in
                    LabeledContent("\(entry.date.formatted(date: .abbreviated, time: .omitted))\(entry.note.isEmpty ? "" : " · \(entry.note)")",
                                   value: money(entry.amount, business.currency))
                }
                .onDelete { offsets in
                    let items = Array(entries.prefix(50))
                    for index in offsets { context.delete(items[index]) }
                    try? context.save()
                }
            }
            .listRowBackground(Theme.card)
        }
    }
}

// MARK: - Editors

struct ActivityEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Business.name) private var businesses: [Business]
    @State private var business: Business?
    @State private var title = ""
    @State private var kind: ActivityKind = .task
    @State private var hasDue = true
    @State private var due = Date.now.startOfDay.adding(days: 1)
    @State private var minutes = 30
    @State private var priority = PriorityLevel.medium.rawValue
    @State private var customer = ""

    init(business: Business?) {
        _business = State(initialValue: business)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if businesses.count > 1 {
                        Picker("Business", selection: $business) {
                            ForEach(businesses) { Text($0.name).tag(Business?.some($0)) }
                        }
                    }
                    TextField("What needs doing", text: $title)
                    Picker("Kind", selection: $kind) {
                        ForEach(ActivityKind.allCases) { Label($0.label, systemImage: $0.icon).tag($0) }
                    }
                    if kind == .followUp || kind == .sales {
                        TextField("Customer", text: $customer)
                    }
                }
                Section {
                    Toggle("Due date", isOn: $hasDue)
                    if hasDue { DatePicker("Due", selection: $due, displayedComponents: .date) }
                    DurationStepper(title: "Time needed", minutes: $minutes, range: 5...480, step: 5)
                    PriorityPicker(raw: $priority)
                }
            }
            .themedForm()
            .navigationTitle("New activity")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add", action: save)
                        .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty || business == nil)
                }
            }
        }
    }

    private func save() {
        let activity = BusinessActivity(title: title, kind: kind, due: hasDue ? due.startOfDay : nil, minutes: minutes)
        activity.priorityRaw = priority
        activity.customerName = customer
        context.insert(activity)
        activity.business = business
        try? context.save()
        dismiss()
    }
}

private struct CustomerEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    var business: Business
    @State private var name = ""
    @State private var contact = ""
    @State private var notes = ""
    @State private var hasFollowUp = false
    @State private var followUp = Date.now.startOfDay.adding(days: 3)

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name", text: $name)
                TextField("Phone, email or handle", text: $contact)
                TextField("Notes", text: $notes, axis: .vertical)
                Toggle("Follow-up date", isOn: $hasFollowUp)
                if hasFollowUp { DatePicker("Follow up on", selection: $followUp, displayedComponents: .date) }
            }
            .themedForm()
            .navigationTitle("New customer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        let customer = Customer(name: name)
                        customer.contact = contact
                        customer.notes = notes
                        customer.nextFollowUp = hasFollowUp ? followUp.startOfDay : nil
                        context.insert(customer)
                        customer.business = business
                        try? context.save()
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}

private struct CustomerDetail: View {
    @Environment(\.modelContext) private var context
    @Bindable var customer: Customer

    var body: some View {
        Form {
            TextField("Name", text: $customer.name)
            TextField("Contact", text: $customer.contact)
            TextField("Notes", text: $customer.notes, axis: .vertical)
            Section {
                Toggle("Follow-up date", isOn: Binding(
                    get: { customer.nextFollowUp != nil },
                    set: { customer.nextFollowUp = $0 ? Date.now.startOfDay.adding(days: 3) : nil }))
                if let date = customer.nextFollowUp {
                    DatePicker("Follow up on", selection: Binding(get: { date }, set: { customer.nextFollowUp = $0.startOfDay }),
                               displayedComponents: .date)
                    Button("Followed up today") {
                        if let business = customer.business {
                            let activity = BusinessActivity(title: "Follow up with \(customer.name)", kind: .followUp,
                                                            due: .now, minutes: 15)
                            activity.customerName = customer.name
                            context.insert(activity)
                            activity.business = business
                            TaskActions.setActivity(activity, done: true, in: context)
                        }
                        customer.nextFollowUp = nil
                        try? context.save()
                    }
                }
            }
        }
        .themedForm()
        .navigationTitle(customer.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct RevenueEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    var business: Business
    @State private var amount: Double?
    @State private var date = Date.now
    @State private var note = ""
    @State private var sales = 1

    var body: some View {
        NavigationStack {
            Form {
                TextField("Amount (\(business.currency))", value: $amount, format: .number).keyboardType(.decimalPad)
                DatePicker("Date", selection: $date, in: ...Date.now, displayedComponents: .date)
                Stepper("Sales: \(sales)", value: $sales, in: 0...1000)
                TextField("Note, e.g. product or customer", text: $note)
            }
            .themedForm()
            .navigationTitle("Record revenue")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard let amount else { return }
                        let entry = RevenueEntry(date: date, amount: amount, note: note, sales: sales)
                        context.insert(entry)
                        entry.business = business
                        try? context.save()
                        dismiss()
                    }
                    .disabled((amount ?? -1) < 0)
                }
            }
        }
        .presentationDetents([.medium])
    }
}
