import Foundation
import NamusKitListings
import NamusKitUI
import SwiftUI

// The draft's fields as bindings for NamusKitUI's fields: each reads the draft and writes a change to it, which the
// model keeps after its autosave's delay.
extension ListingDraftModel {
    /// The draft's category, for a category picker. A change asks for the new category's attributes; values given for
    /// the old one's stay until the draft is submitted, which drops those that don't apply.
    public var category: Binding<ListingCategory.ID?> {
        Binding(get: { self.draft.categoryID }, set: { id in self.edit { $0.categoryID = id } })
    }

    /// The text of `field`: the title, the details, or a text attribute, whose value goes when it's emptied. Any other
    /// field reads as empty and takes nothing.
    public func text(_ field: ListingField) -> Binding<String> {
        Binding(
            get: {
                switch field {
                case .title: return self.draft.content.title
                case .details: return self.draft.content.details
                case .attribute(let key):
                    guard case .text(let text)? = self.draft.content.attributes[key] else { return "" }
                    return text
                default: return ""
                }
            },
            set: { text in
                switch field {
                case .title: self.edit { $0.content.title = text }
                case .details: self.edit { $0.content.details = text }
                case .attribute(let key):
                    self.setAttribute(key, text.isEmpty ? nil : .text(text))
                default: break
                }
            }
        )
    }

    /// The price, or a range's lowest, in the model's currency; nil for none, which clears the whole price.
    public var price: Binding<Decimal?> {
        Binding(
            get: { self.draft.content.pricing?.amount },
            set: { amount in
                self.edit { draft in
                    guard let amount else {
                        draft.content.pricing = nil
                        return
                    }
                    if draft.content.pricing == nil {
                        draft.content.pricing = Listing.Pricing(amount: amount, currencyCode: self.currencyCode)
                    } else {
                        draft.content.pricing?.amount = amount
                    }
                }
            }
        )
    }

    /// A price range's highest amount; nil for one price. It takes a value once there's a price.
    public var upperPrice: Binding<Decimal?> {
        pricing(\.upperAmount, default: nil)
    }

    /// The period the price is due per; nil for once. It takes a value once there's a price.
    public var pricePeriod: Binding<Listing.Pricing.Period?> {
        pricing(\.period, default: nil)
    }

    /// Whether the price is open to offers. It takes a value once there's a price.
    public var isNegotiable: Binding<Bool> {
        pricing(\.isNegotiable, default: false)
    }

    /// The amount of a number or money attribute, money in the model's currency; nil for none.
    public func amount(_ key: ListingAttribute.Key) -> Binding<Decimal?> {
        Binding(
            get: {
                switch self.draft.content.attributes[key] {
                case .number(let number)?: number
                case .money(let amount, _)?: amount
                default: nil
                }
            },
            set: { amount in
                switch self.attribute(key)?.kind {
                case .number?: self.setAttribute(key, amount.map(AttributeValue.number))
                case .money?: self.setAttribute(key, amount.map { .money($0, currencyCode: self.currencyCode) })
                default: break
                }
            }
        )
    }

    /// The one option chosen for a choice attribute, by its identifier; nil for none.
    public func choice(_ key: ListingAttribute.Key) -> Binding<String?> {
        Binding(
            get: {
                guard case .choice(let ids)? = self.draft.content.attributes[key] else { return nil }
                return ids.count == 1 ? ids.first : nil
            },
            set: { id in self.setAttribute(key, id.map { .choice([$0]) }) }
        )
    }

    /// The options chosen for a choice attribute of several, by their identifiers; empty for none.
    public func choices(_ key: ListingAttribute.Key) -> Binding<Set<String>> {
        Binding(
            get: {
                guard case .choice(let ids)? = self.draft.content.attributes[key] else { return [] }
                return ids
            },
            set: { ids in self.setAttribute(key, ids.isEmpty ? nil : .choice(ids)) }
        )
    }

    /// Whether a flag attribute is on; off while it has no value.
    public func flag(_ key: ListingAttribute.Key) -> Binding<Bool> {
        Binding(
            get: {
                guard case .flag(let isOn)? = self.draft.content.attributes[key] else { return false }
                return isOn
            },
            set: { isOn in self.setAttribute(key, .flag(isOn)) }
        )
    }

    /// The day of a date attribute, as the start of that day in the model's time zone; nil for none. A date picker's
    /// date is kept as its day there.
    public func date(_ key: ListingAttribute.Key) -> Binding<Date?> {
        Binding(
            get: {
                guard case .date(let day)? = self.draft.content.attributes[key] else { return nil }
                return self.calendar.date(from: day)
            },
            set: { date in
                let day = date.map { self.calendar.dateComponents([.year, .month, .day], from: $0) }
                self.setAttribute(key, day.map(AttributeValue.date))
            }
        )
    }

    /// Where the listing is; nil for nowhere given.
    public var locality: Binding<Listing.Locality?> {
        Binding(get: { self.draft.content.locality }, set: { locality in self.edit { $0.content.locality = locality } })
    }

    /// The draft's photos, the cover first, for a `PhotoSlotGrid`: each found by its identifier, its image loaded
    /// through the app's loader by that identifier, as the centre's `photoData(_:)` gives the bytes, and read by its
    /// caption or the title. Each shows its upload as the centre reports it: waiting, on its way, or failed, for the
    /// grid's Try Again to call ``retryUpload(of:)``, and complete once the backend keeps it. Reordering and removing
    /// write through, and a photo removed has its upload stopped; photos are added with
    /// ``addPhoto(_:contentType:caption:)``.
    public var photos: Binding<[PhotoSlotGrid.Photo]> {
        Binding(
            get: {
                self.draft.content.photos.map { photo in
                    PhotoSlotGrid.Photo(
                        id: photo.id.rawValue,
                        image: ImageReference(
                            id: photo.id.rawValue,
                            accessibilityLabel: Text(verbatim: photo.caption ?? self.draft.content.title)
                        ),
                        upload: self.upload(of: photo)
                    )
                }
            },
            set: { shown in
                self.edit { draft in
                    let kept = draft.content.photos
                    draft.content.photos = shown.compactMap { slot in kept.first { $0.id.rawValue == slot.id } }
                }
            }
        )
    }

    // MARK: Helpers

    /// A binding to one part of the price, reading `fallback` while there's no price, and writing only once there's
    /// one.
    private func pricing<Value: Sendable>(
        _ part: WritableKeyPath<Listing.Pricing, Value> & Sendable,
        default fallback: Value
    ) -> Binding<Value> {
        Binding(
            get: { self.draft.content.pricing?[keyPath: part] ?? fallback },
            set: { value in self.edit { $0.content.pricing?[keyPath: part] = value } }
        )
    }

    /// Gives the attribute `key` the value `value`, or removes its value for nil.
    private func setAttribute(_ key: ListingAttribute.Key, _ value: AttributeValue?) {
        edit { $0.content.attributes[key] = value }
    }

    /// The Gregorian calendar in the model's time zone, in which a date field's day is read.
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }
}
