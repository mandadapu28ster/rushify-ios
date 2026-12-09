import SwiftUI

private struct PFField: View {
    let label: String
    @Binding var text: String
    let id: String
    var keyboard: UIKeyboardType = .default
    var hint = ""
    var error: String?
    @FocusState private var focused: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.r(12, .medium)).foregroundStyle(RColors.muted)
            TextField("", text: $text, prompt: Text(hint).foregroundStyle(RColors.muted.opacity(0.6)))
                .focused($focused).textFieldStyle(.plain).keyboardType(keyboard)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .font(.r(16)).foregroundStyle(RColors.text)
                .padding(.horizontal, 12).frame(minHeight: 48)
                .background(RColors.variant, in: RoundedRectangle(cornerRadius: RRadius.control))
                .overlay(RoundedRectangle(cornerRadius: RRadius.control).strokeBorder(error != nil ? RColors.loss : (focused ? RColors.accent : Color.clear), lineWidth: 1.5))
                .accessibilityLabel(label).accessibilityIdentifier(id)
            if let error { Text(error).font(.r(12)).foregroundStyle(RColors.loss).accessibilityIdentifier("\(id)_error") }
        }
    }
}

/// Add a home or change one: postcode lookup, address and UPRN choice, Land Registry auto-fill and the mortgage numbers.
struct PropertyFormSheet: View {
    @ObservedObject var vm: PropertyViewModel
    @State private var form: PropertyForm
    @State private var errors: [PropertyField: String] = [:]
    @State private var saveError: String?
    @State private var confirmRemove = false
    @State private var saving = false
    let onClose: () -> Void

    init(vm: PropertyViewModel, initial: PropertyForm, onClose: @escaping () -> Void) {
        self.vm = vm; self.onClose = onClose
        _form = State(initialValue: initial)
    }

    private var lookup: PropertyLookupUi { vm.lookup }
    private var addresses: [String] { lookup.result?.addresses ?? [] }
    private var uprns: [String] { lookup.result?.uprns ?? [] }
    private var staged: PropertyLookupDetail? {
        guard let d = lookup.result?.details[form.addressLine], let p = d.lastSoldPrice, p > 0 else { return nil }
        return d
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(form.isNew ? "Add New Home" : "Settings for \(form.name)").font(.r(20, .bold)).foregroundStyle(RColors.text).propId("pf_title")
                    Spacer()
                    Button(action: onClose) { Image(systemName: "xmark.circle.fill").font(.r(22)).foregroundStyle(RColors.muted) }
                        .accessibilityLabel("Close").propId("pf_close")
                }
                if let e = saveError { Banner(text: e, color: RColors.loss).propId("pf_save_error") }
                PFField(label: "Property name / nickname", text: $form.name, id: "pf_name", error: errors[.name])
                postcodeBlock
                if !addresses.isEmpty { addressList }
                if !uprns.isEmpty { uprnList }
                if let s = staged { autoFillBlock(s) }
                PFField(label: "Address", text: $form.addressLine, id: "pf_address", hint: "Choose above or type it", error: nil)
                kindPicker
                HStack(alignment: .top, spacing: 10) {
                    PFField(label: "Purchase price (£)", text: $form.price, id: "pf_price", keyboard: .decimalPad, error: errors[.price])
                    PFField(label: "Purchase date", text: $form.date, id: "pf_date", keyboard: .numbersAndPunctuation, hint: "YYYY-MM", error: errors[.date])
                }
                HStack(alignment: .top, spacing: 10) {
                    PFField(label: "Cash deposit (£)", text: $form.deposit, id: "pf_deposit", keyboard: .decimalPad, error: errors[.deposit])
                    PFField(label: "Interest rate (% p.a.)", text: $form.rate, id: "pf_rate", keyboard: .decimalPad, error: errors[.rate])
                }
                HStack(alignment: .top, spacing: 10) {
                    PFField(label: "Mortgage term (years)", text: $form.term, id: "pf_term", keyboard: .numberPad, error: errors[.term])
                    PFField(label: "Overpayment (£/mo)", text: $form.overpayment, id: "pf_overpay", keyboard: .decimalPad, error: errors[.overpayment])
                }
                Toggle(isOn: $form.interestOnly) { Text("Interest-only mortgage (capital paid via balloon)").font(.r(13)).foregroundStyle(RColors.text) }
                    .tint(RColors.accent).propId("pf_interest_only")
                Divider().overlay(Color.rHairline)
                buttons
            }
            .padding(20)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(RColors.bg.ignoresSafeArea())
        .presentationDetents([.large])
        .accessibilityElement(children: .contain).propId("property_form")
        .onAppear { vm.resetLookup() }
        .onChange(of: form) { _, _ in if !errors.isEmpty { errors = form.validate() } }
        .alert(PropertyMessages.removeTitle(form.name), isPresented: $confirmRemove) {
            Button("Remove", role: .destructive) {
                guard let id = form.id else { return }
                Task { if let e = await vm.remove(id) { saveError = e } else { onClose() } }
            }.propId("pf_confirm_remove")
            Button("Cancel", role: .cancel) {}
        } message: { Text(PropertyMessages.removeMessage) }
    }

    private var postcodeBlock: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .bottom, spacing: 8) {
                PFField(label: "UK postcode", text: Binding(get: { form.postcode }, set: { form.postcode = $0.uppercased() }), id: "pf_postcode", hint: "e.g. OX11 6GS", error: errors[.postcode])
                Button { Task { await vm.findAddresses(form.postcode) } } label: { Text(lookup.loading ? "Searching…" : "Find addresses") }
                    .buttonStyle(RSecondaryButtonStyle()).disabled(lookup.loading).propId("pf_find")
            }
            if let m = lookup.message { Text(m).font(.r(12)).foregroundStyle(lookup.failed ? RColors.loss : RColors.muted).propId("pf_lookup_message") }
        }
    }

    private var addressList: some View {
        VStack(alignment: .leading, spacing: 6) {
            Muted("Select registered address (\(addresses.count) found)")
            ForEach(Array(addresses.enumerated()), id: \.offset) { i, a in
                Button { pick(a, index: i) } label: {
                    HStack {
                        Text(a).font(.r(14)).foregroundStyle(RColors.text).multilineTextAlignment(.leading)
                        Spacer()
                        if form.addressLine == a { Image(systemName: "checkmark").foregroundStyle(RColors.accent) }
                    }.padding(10).frame(maxWidth: .infinity, alignment: .leading)
                        .background(form.addressLine == a ? RColors.accent.opacity(0.14) : RColors.variant, in: RoundedRectangle(cornerRadius: 10))
                }.buttonStyle(.plain).accessibilityAddTraits(form.addressLine == a ? .isSelected : []).propId("pf_addr_\(i)")
            }
        }.accessibilityElement(children: .contain).propId("pf_addresses")
    }

    private var uprnList: some View {
        VStack(alignment: .leading, spacing: 6) {
            Muted("Matched Ordnance Survey UPRN")
            ForEach(Array(uprns.enumerated()), id: \.offset) { i, u in
                Button { form.uprn = form.uprn == u ? "" : u } label: {
                    HStack {
                        Text("UPRN: \(u)").font(.r(14)).foregroundStyle(RColors.text)
                        Spacer()
                        if form.uprn == u { Image(systemName: "checkmark").foregroundStyle(RColors.accent) }
                    }.padding(10).background(form.uprn == u ? RColors.accent.opacity(0.14) : RColors.variant, in: RoundedRectangle(cornerRadius: 10))
                }.buttonStyle(.plain).accessibilityAddTraits(form.uprn == u ? .isSelected : []).propId("pf_uprn_\(i)")
            }
        }.accessibilityElement(children: .contain).propId("pf_uprns")
    }

    private func autoFillBlock(_ d: PropertyLookupDetail) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Official completion record: \(PropertyFmt.gbp(d.lastSoldPrice)) on \(PropertyFmt.date(d.lastSoldDate)) (\(d.tenure ?? "Freehold") \(d.propertyType ?? ""))")
                .font(.r(12)).foregroundStyle(RColors.accent)
            Button { form.autoFill(from: d) } label: { Text("Auto-fill purchase details") }.buttonStyle(RSecondaryButtonStyle()).propId("pf_autofill")
        }
        .padding(12).background(RColors.accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 12)).accessibilityElement(children: .contain).propId("pf_staged")
    }

    private var kindPicker: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Property type (HPI sub-index)").font(.r(12, .medium)).foregroundStyle(RColors.muted)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(PropertyKind.allCases) { k in
                        Chip(text: k.label, selected: form.kind == k) { form.kind = k }.propId("pf_type_\(k.rawValue)")
                    }
                }
            }
        }
    }

    private var buttons: some View {
        VStack(spacing: 10) {
            Button { save() } label: { Text(saving ? "Saving…" : (form.isNew ? "Add Property" : "Save Settings")) }
                .buttonStyle(RPrimaryButtonStyle()).disabled(saving).propId("pf_save")
            HStack(spacing: 10) {
                Button(action: onClose) { Text("Cancel").frame(maxWidth: .infinity) }.buttonStyle(RSecondaryButtonStyle()).propId("pf_cancel")
                if !form.isNew {
                    Button { confirmRemove = true } label: { Text("Remove Property").frame(maxWidth: .infinity) }
                        .buttonStyle(RSecondaryButtonStyle(destructive: true)).propId("pf_remove")
                }
            }
        }
    }

    private func pick(_ a: String, index: Int) {
        form.addressLine = a
        if uprns.indices.contains(index) { form.uprn = uprns[index] }       // the web matches the UPRN by position
    }

    private func save() {
        saveError = nil
        let e = form.validate()
        errors = e
        guard e.isEmpty else { return }
        saving = true
        Task {
            let problem = await vm.save(form)
            saving = false
            if let problem { saveError = problem } else { onClose() }
        }
    }
}

private extension View {
    func propId(_ id: String) -> some View { accessibilityIdentifier(id) }
}
