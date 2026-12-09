import SwiftUI

private struct PFField: View {
    let label: String
    @Binding var text: String
    let id: String
    var keyboard: UIKeyboardType = .default
    var hint = ""
    var error: String?
    var trailing: AnyView? = nil
    @FocusState private var focused: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.r(12, .medium)).foregroundStyle(RColors.muted)
            HStack(spacing: 8) {
            TextField("", text: $text, prompt: Text(hint).foregroundStyle(RColors.muted.opacity(0.6)))
                .focused($focused).textFieldStyle(.plain).keyboardType(keyboard)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .font(.r(16)).foregroundStyle(RColors.text)
                .padding(.horizontal, 12).frame(minHeight: 48)
                .background(RColors.variant, in: RoundedRectangle(cornerRadius: RRadius.control))
                .overlay(RoundedRectangle(cornerRadius: RRadius.control).strokeBorder(error != nil ? RColors.loss : (focused ? RColors.accent : Color.clear), lineWidth: 1.5))
                .accessibilityLabel(label).accessibilityIdentifier(id)
                if let trailing { trailing }   // same row as the input (button label is 48 pt tall like the input), so errors below never shift it
            }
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
    @State private var addressFilter = ""
    @State private var changingAddress = false
    @State private var pickTick = 0
    let onClose: () -> Void

    init(vm: PropertyViewModel, initial: PropertyForm, onClose: @escaping () -> Void) {
        self.vm = vm; self.onClose = onClose
        _form = State(initialValue: initial)
    }

    private var lookup: PropertyLookupUi { vm.lookup }
    private var addresses: [String] { lookup.result?.addresses ?? [] }
    private var uprns: [String] { lookup.result?.uprns ?? [] }
    /// The chosen address came from the lookup list: show it as a compact card instead of the whole list.
    private var pickedFromLookup: Bool { !form.addressLine.isEmpty && addresses.contains(form.addressLine) }
    private var showPicker: Bool { !addresses.isEmpty && (!pickedFromLookup || changingAddress) }
    private var staged: PropertyLookupDetail? {
        guard let d = lookup.result?.details[form.addressLine], let p = d.lastSoldPrice, p > 0 else { return nil }
        return d
    }

    var body: some View {
        ScrollViewReader { proxy in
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
                if showPicker { addressPicker } else if pickedFromLookup { selectedCard }
                if addresses.isEmpty && !uprns.isEmpty { uprnList }
                if let s = staged, !showPicker { autoFillBlock(s) }
                PFField(label: "Address", text: $form.addressLine, id: "pf_address", hint: addresses.isEmpty ? "Type it, or find it by postcode above" : "Choose above or type it", error: nil)
                kindPicker
                HStack(alignment: .top, spacing: 10) {
                    PFField(label: "Purchase price (£)", text: $form.price, id: "pf_price", keyboard: .decimalPad, error: errors[.price])
                    PFField(label: "Purchase date", text: $form.date, id: "pf_date", keyboard: .numbersAndPunctuation, hint: "YYYY-MM", error: errors[.date])
                }.id("pf_price_row")
                HStack(alignment: .top, spacing: 10) {
                    PFField(label: "Cash deposit (£)", text: $form.deposit, id: "pf_deposit", keyboard: .decimalPad, error: errors[.deposit])
                    PFField(label: "Interest rate (% p.a.)", text: $form.rate, id: "pf_rate", keyboard: .decimalPad, error: errors[.rate])
                }
                HStack(alignment: .top, spacing: 10) {
                    PFField(label: "Mortgage term (years)", text: $form.term, id: "pf_term", keyboard: .numberPad, error: errors[.term])
                    PFField(label: "Overpayment (£/mo)", text: $form.overpayment, id: "pf_overpay", keyboard: .decimalPad, error: errors[.overpayment])
                }
                valuationBlock
                Toggle(isOn: $form.interestOnly) { Text("Interest-only mortgage (capital paid via balloon)").font(.r(13)).foregroundStyle(RColors.text) }
                    .tint(RColors.accent).propId("pf_interest_only")
                Divider().overlay(Color.rHairline)
                buttons
            }
            .padding(20)
        }
        .scrollDismissesKeyboard(.interactively)
        .onChange(of: pickTick) { _, _ in
            // After choosing an address, bring the next thing to fill in (purchase price) into view.
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 200_000_000)
                withAnimation(.easeInOut(duration: 0.3)) { proxy.scrollTo("pf_price_row", anchor: .center) }
            }
        }
        }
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
            PFField(label: "UK postcode", text: Binding(get: { form.postcode }, set: { form.postcode = $0.uppercased() }), id: "pf_postcode", hint: "e.g. OX11 6GS", error: errors[.postcode],
                    trailing: AnyView(
                        Button { Task { await vm.findAddresses(form.postcode) } } label: { Text(lookup.loading ? "Searching…" : "Find addresses").lineLimit(1).fixedSize().frame(minHeight: 48) }
                            .buttonStyle(RSecondaryButtonStyle()).disabled(lookup.loading).propId("pf_find")))
            if let m = lookup.message { Text(m).font(.r(12)).foregroundStyle(lookup.failed ? RColors.loss : RColors.muted).propId("pf_lookup_message") }
        }
    }

    private var addressPicker: some View {
        let result = PropertyAddressFilter.filter(addresses, query: addressFilter)
        return VStack(alignment: .leading, spacing: 8) {
            Muted("Select your address (\(addresses.count) found)")
            PFField(label: "Filter", text: $addressFilter, id: "pf_filter", hint: "House number or street", error: nil)
            if result.visible.isEmpty {
                Muted("No address matches \u{201C}\(addressFilter.trimmingCharacters(in: .whitespaces))\u{201D}.").propId("pf_no_match")
            }
            ForEach(result.visible, id: \.index) { m in
                Button { pick(m.text, index: m.index) } label: {
                    HStack {
                        Text(m.text).font(.r(14)).foregroundStyle(RColors.text).multilineTextAlignment(.leading)
                        Spacer()
                        if form.addressLine == m.text { Image(systemName: "checkmark").foregroundStyle(RColors.accent) }
                    }.padding(10).frame(maxWidth: .infinity, alignment: .leading)
                        .background(form.addressLine == m.text ? RColors.accent.opacity(0.14) : RColors.variant, in: RoundedRectangle(cornerRadius: 10))
                }.buttonStyle(.plain).accessibilityAddTraits(form.addressLine == m.text ? .isSelected : []).propId("pf_addr_\(m.index)")
            }
            if result.hiddenCount > 0 {
                Muted("Showing \(result.visible.count) of \(result.total). Type a house number or street to narrow it down.").propId("pf_more_hint")
            }
        }.accessibilityElement(children: .contain).propId("pf_addresses")
    }

    private var selectedCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(RColors.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(form.addressLine).font(.r(15, .semibold)).foregroundStyle(RColors.text).propId("pf_selected_address")
                    if !form.uprn.isEmpty { Text("UPRN: \(form.uprn)").font(.r(12)).foregroundStyle(RColors.muted).propId("pf_selected_uprn") }
                }
                Spacer()
            }
            Button { changingAddress = true; addressFilter = "" } label: { Text("Change address") }
                .buttonStyle(RSecondaryButtonStyle()).propId("pf_change_address")
        }
        .padding(12).background(RColors.accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .contain).propId("pf_selected")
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

    /// Own valuation: empty = the area estimate (UK HPI) is used. The note says which, and what the figure also changes.
    private var valuationBlock: some View {
        let summary: PropertySummary? = vm.calc?.property?.id == form.id ? vm.calc?.results?.summary : nil
        return VStack(alignment: .leading, spacing: 6) {
            PFField(label: "Current valuation (£)", text: $form.valuation, id: "pf_valuation", keyboard: .decimalPad, hint: "Automatic area estimate", error: errors[.valuation],
                    trailing: form.valuation.isEmpty ? nil : AnyView(
                        Button { form.valuation = "" } label: { Text("Use automatic estimate").lineLimit(2).multilineTextAlignment(.center).frame(minHeight: 48) }
                            .buttonStyle(RSecondaryButtonStyle()).propId("pf_use_estimate")))
            Text(PropertyValuation.note(typed: form.valuation, isEditing: !form.isNew, summary: summary))
                .font(.r(12)).foregroundStyle(RColors.muted).fixedSize(horizontal: false, vertical: true).propId("pf_valuation_note")
        }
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
        form.uprn = uprns.indices.contains(index) ? uprns[index] : ""       // the web matches the UPRN by position
        changingAddress = false; addressFilter = ""
        pickTick += 1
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
