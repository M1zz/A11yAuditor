import SwiftUI

// ⚠️ This app is intentionally inaccessible. Every "VIOLATION" comment is something A11y Auditor should report.
// Use it to try the tool:  a11y-audit --project A11yAuditor.xcodeproj --scheme A11yDemo

@main
struct A11yDemoApp: App {
    var body: some Scene {
        WindowGroup {
            TabView {
                ShopView()
                    .tabItem { Label("Shop", systemImage: "bag") }
                ProfileView()
                    .tabItem { Label("Profile", systemImage: "person") }
            }
        }
    }
}

struct Product: Identifiable, Hashable {
    let id: Int
    let name: String
    let price: String
}

private let products = [
    Product(id: 1, name: "Pour-over Kettle", price: "₩49,000"),
    Product(id: 2, name: "Milk Pitcher", price: "₩18,000"),
    Product(id: 3, name: "Hand Grinder", price: "₩89,000"),
]

struct ShopView: View {
    @State private var showFilter = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    // VIOLATION: low contrast text (light gray on white).
                    Text("Free shipping over ₩30,000")
                        .foregroundStyle(Color(white: 0.82))
                }
                ForEach(products) { p in
                    NavigationLink(value: p) {
                        HStack {
                            Text(p.name)
                            Spacer()
                            Text(p.price).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("Shop")
            .navigationDestination(for: Product.self) { ProductDetailView(product: $0) }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showFilter = true } label: {
                        Image(systemName: "line.3.horizontal.decrease")
                    }
                    // VIOLATION: machine-like label read aloud.
                    .accessibilityLabel("btn_filter")
                }
            }
            .sheet(isPresented: $showFilter) { FilterSheet() }
        }
    }
}

struct ProductDetailView: View {
    let product: Product
    @State private var quantity = 1
    @State private var note = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // VIOLATION: decorative-looking image with no label but exposed as an element.
                Image(systemName: "cup.and.saucer.fill")
                    .resizable()
                    .scaledToFit()
                    .frame(height: 160)
                    .frame(maxWidth: .infinity)
                    .accessibilityAddTraits(.isImage)

                // VIOLATION: fixed font size (no Dynamic Type) and clipped text.
                Text("\(product.name) — handcrafted, limited edition, ships in two days")
                    .font(.system(size: 17))
                    .lineLimit(1)
                    .frame(width: 220, alignment: .leading)

                HStack(spacing: 6) {
                    // VIOLATION: 22×22 pt touch targets.
                    Button { quantity = max(1, quantity - 1) } label: { Image(systemName: "minus") }
                        .frame(width: 22, height: 22)
                        .accessibilityLabel("ic_minus")
                    Text("\(quantity)")
                    Button { quantity += 1 } label: { Image(systemName: "plus") }
                        .frame(width: 22, height: 22)
                }

                // VIOLATION: placeholder-only text field.
                TextField("Gift message", text: $note)
                    .textFieldStyle(.roundedBorder)

                // VIOLATION: label repeats the trait.
                Button("Add to cart button") {}
                    .buttonStyle(.borderedProminent)

                // Skipped by the crawler's deny list ("buy").
                Button("Buy now") {}
            }
            .padding()
        }
        .navigationTitle(product.name)
    }
}

struct FilterSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var inStock = true

    var body: some View {
        NavigationStack {
            Form {
                Toggle("In stock only", isOn: $inStock)
                HStack {
                    // VIOLATION: two "Edit" buttons nobody can tell apart.
                    Text("Price range")
                    Spacer()
                    Button("Edit") {}
                }
                HStack {
                    Text("Brand")
                    Spacer()
                    Button("Edit") {}
                }
            }
            .navigationTitle("Filter")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    // VIOLATION: icon-only button with no label at all.
                    Button { dismiss() } label: { Image(systemName: "xmark.circle.fill") }
                        .accessibilityLabel("")
                }
            }
        }
    }
}

struct ProfileView: View {
    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                Image(systemName: "person.crop.circle")
                    .font(.system(size: 72))
                    .accessibilityLabel("Profile photo")
                Text("Leeo").font(.title.bold())

                // ✅ Accessible reference: proper label, 44 pt target, Dynamic Type.
                Button {
                } label: {
                    Label("Edit profile", systemImage: "pencil")
                        .frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.bordered)

                // VIOLATION: tiny unlabeled icon button.
                Button {} label: { Image(systemName: "gearshape").font(.system(size: 12)) }
                    .frame(width: 20, height: 20)
                    .accessibilityLabel("")
            }
            .navigationTitle("Profile")
        }
    }
}
