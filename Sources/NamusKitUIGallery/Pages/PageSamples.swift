import NamusKitUI
import SwiftUI

/// The pages: screens wired from a template, the kit's components and sample data, each in the states a person meets
/// it in. Each is a gallery sample in its gallery state, and opens in the shell from its own preview and from the
/// pages' gallery (``PageGallery``), where its states, the themes and the accessibility settings can be switched.
enum PageSample: String, CaseIterable, Identifiable {
    case productGrid
    case productDetail
    case cart
    case checkout
    case outcome
    case profileDetail
    case discovery
    case requests
    case profileEdit
    case notifications
    case conversation
    case inbox
    case call
    case calls
    case info
    case settings
    case signIn
    case onboarding
    case search
    case lock
    case shareCode
    case orderDetail
    case reviews
    case matchList
    case deleteAccount
    case sellerChat
    case matchChat
    case chatMedia
    case mediaSend
    case placePicker
    case history
    case returns
    case productSearch
    case landing
    case home
    case wishlist
    case updates
    case deals
    case store

    /// The folders pages sit in, by what they do, as the templates' are.
    enum Folder: String, CaseIterable {
        case lists
        case details
        case flows
        case media
        case forms
        case conversation
        case calls
        case security
        case sharing
        case places
        case frame

        /// The folder's name.
        var title: String {
            PageNames.words(rawValue)
        }
    }

    var id: Self {
        self
    }

    /// The page's name in words.
    var title: String {
        PageNames.words(rawValue)
    }

    /// The folder the page sits in.
    var folder: Folder {
        switch self {
        case .productGrid, .cart, .requests, .notifications: .lists
        case .productDetail, .profileDetail: .details
        case .checkout, .outcome: .flows
        case .discovery: .media
        case .profileEdit: .forms
        case .conversation: .conversation
        case .inbox: .lists
        case .call: .calls
        case .calls: .lists
        case .info: .details
        case .settings: .forms
        case .signIn: .flows
        case .onboarding: .flows
        case .search: .lists
        case .lock: .security
        case .shareCode: .sharing
        case .orderDetail: .details
        case .reviews: .lists
        case .matchList: .lists
        case .deleteAccount: .flows
        case .sellerChat: .conversation
        case .matchChat: .conversation
        case .chatMedia: .media
        case .mediaSend: .media
        case .placePicker: .places
        case .history: .lists
        case .returns: .flows
        case .productSearch: .lists
        case .landing: .lists
        case .home: .lists
        case .wishlist: .lists
        case .updates: .lists
        case .deals: .lists
        case .store: .frame
        }
    }
}

/// One page in its gallery state, a phone's size, with the gallery's image loader and the theme above it.
struct PageSampleView: View {
    let sample: PageSample

    @State private var images = SampleImageLoader()

    private static let width: CGFloat = 358
    private static let height: CGFloat = 520

    var body: some View {
        Group {
            switch sample {
            case .productGrid: ProductGridPage(state: .gallery)
            case .productDetail: ProductDetailPage(state: .gallery)
            case .cart: CartPage(state: .gallery)
            case .checkout: CheckoutPage(state: .gallery)
            case .outcome: OutcomePage(state: .gallery)
            case .profileDetail: ProfileDetailPage(state: .gallery)
            case .discovery: DiscoveryPage(state: .gallery)
            case .requests: RequestsPage(state: .gallery)
            case .profileEdit: ProfileEditPage(state: .gallery)
            case .notifications: NotificationsPage(state: .gallery)
            case .conversation: ConversationPage(state: .gallery)
            case .inbox: InboxPage(state: .gallery)
            case .call: CallPage(state: .gallery)
            case .calls: CallsPage(state: .gallery)
            case .info: InfoPage(state: .gallery)
            case .settings: SettingsPage(state: .gallery)
            case .signIn: SignInPage(state: .gallery)
            case .onboarding: OnboardingPage(state: .gallery)
            case .search: SearchPage(state: .gallery)
            case .lock: LockPage(state: .gallery)
            case .shareCode: ShareCodePage(state: .gallery)
            case .orderDetail: OrderDetailPage(state: .gallery)
            case .reviews: ReviewsPage(state: .gallery)
            case .matchList: MatchListPage(state: .gallery)
            case .deleteAccount: DeleteAccountPage(state: .gallery)
            case .sellerChat: SellerChatPage(state: .gallery)
            case .matchChat: MatchChatPage(state: .gallery)
            case .chatMedia: ChatMediaPage(state: .gallery)
            case .mediaSend: MediaSendPage(state: .gallery)
            case .placePicker: PlacePickerPage(state: .gallery)
            case .history: HistoryPage(state: .gallery)
            case .returns: ReturnsPage(state: .gallery)
            case .productSearch: ProductSearchPage(state: .gallery)
            case .landing: LandingPage(state: .gallery)
            case .home: HomePage(state: .gallery)
            case .wishlist: WishlistPage(state: .gallery)
            case .updates: UpdatesPage(state: .gallery)
            case .deals: DealsPage(state: .gallery)
            case .store: StorePage(state: .gallery)
            }
        }
        .frame(width: Self.width, height: Self.height)
        .imageLoader(images)
    }
}

/// One page in its shell, as its preview and the pages' gallery open it.
struct PageSampleRoot: View {
    let sample: PageSample

    var body: some View {
        switch sample {
        case .productGrid: PagePreview(sample) { (state: ProductGridState) in ProductGridPage(state: state) }
        case .productDetail: PagePreview(sample) { (state: ProductDetailState) in ProductDetailPage(state: state) }
        case .cart: PagePreview(sample) { (state: CartState) in CartPage(state: state) }
        case .checkout: PagePreview(sample) { (state: CheckoutState) in CheckoutPage(state: state) }
        case .outcome: PagePreview(sample) { (state: OutcomeState) in OutcomePage(state: state) }
        case .profileDetail: PagePreview(sample) { (state: ProfileDetailState) in ProfileDetailPage(state: state) }
        case .discovery: PagePreview(sample) { (state: DiscoveryState) in DiscoveryPage(state: state) }
        case .requests: PagePreview(sample) { (state: RequestsState) in RequestsPage(state: state) }
        case .profileEdit: PagePreview(sample) { (state: ProfileEditState) in ProfileEditPage(state: state) }
        case .notifications: PagePreview(sample) { (state: NotificationsState) in NotificationsPage(state: state) }
        case .conversation: PagePreview(sample) { (state: ConversationState) in ConversationPage(state: state) }
        case .inbox: PagePreview(sample) { (state: InboxState) in InboxPage(state: state) }
        case .call: PagePreview(sample) { (state: CallPageState) in CallPage(state: state) }
        case .calls: PagePreview(sample) { (state: CallsState) in CallsPage(state: state) }
        case .info: PagePreview(sample) { (state: InfoState) in InfoPage(state: state) }
        case .settings: PagePreview(sample) { (state: SettingsState) in SettingsPage(state: state) }
        case .signIn: PagePreview(sample) { (state: SignInState) in SignInPage(state: state) }
        case .onboarding: PagePreview(sample) { (state: OnboardingState) in OnboardingPage(state: state) }
        case .search: PagePreview(sample) { (state: SearchState) in SearchPage(state: state) }
        case .lock: PagePreview(sample) { (state: LockState) in LockPage(state: state) }
        case .shareCode: PagePreview(sample) { (state: ShareCodeState) in ShareCodePage(state: state) }
        case .orderDetail: PagePreview(sample) { (state: OrderDetailState) in OrderDetailPage(state: state) }
        case .reviews: PagePreview(sample) { (state: ReviewsState) in ReviewsPage(state: state) }
        case .matchList: PagePreview(sample) { (state: MatchListState) in MatchListPage(state: state) }
        case .deleteAccount: PagePreview(sample) { (state: DeleteAccountState) in DeleteAccountPage(state: state) }
        case .sellerChat: PagePreview(sample) { (state: SellerChatState) in SellerChatPage(state: state) }
        case .matchChat: PagePreview(sample) { (state: MatchChatState) in MatchChatPage(state: state) }
        case .chatMedia: PagePreview(sample) { (state: ChatMediaState) in ChatMediaPage(state: state) }
        case .mediaSend: PagePreview(sample) { (state: MediaSendState) in MediaSendPage(state: state) }
        case .placePicker: PagePreview(sample) { (state: PlacePickerState) in PlacePickerPage(state: state) }
        case .history: PagePreview(sample) { (state: HistoryState) in HistoryPage(state: state) }
        case .returns: PagePreview(sample) { (state: ReturnsState) in ReturnsPage(state: state) }
        case .productSearch: PagePreview(sample) { (state: ProductSearchState) in ProductSearchPage(state: state) }
        case .landing: PagePreview(sample) { (state: LandingState) in LandingPage(state: state) }
        case .home: PagePreview(sample) { (state: HomeState) in HomePage(state: state) }
        case .wishlist: PagePreview(sample) { (state: WishlistState) in WishlistPage(state: state) }
        case .updates: PagePreview(sample) { (state: UpdatesState) in UpdatesPage(state: state) }
        case .deals: PagePreview(sample) { (state: DealsState) in DealsPage(state: state) }
        case .store: PagePreview(sample) { (state: StoreState) in StorePage(state: state) }
        }
    }
}
