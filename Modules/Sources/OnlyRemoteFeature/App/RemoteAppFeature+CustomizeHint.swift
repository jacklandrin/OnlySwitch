extension RemoteAppFeature.State {
    var showsCustomizeEditingHint: Bool {
        selectedPage == .customize && selectedMacID != nil && selectedMacID == customize.macID
            && customize.canEdit && customize.isEditing == false && didDismissCustomizeEditingHint == false
    }
}
