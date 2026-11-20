import SwiftUI

#if DEBUG
#Preview("Player – playing") { PlayerPreview(scenario: .single) }
#Preview("Player – reconnecting") { PlayerPreview(scenario: .reconnecting) }
#Preview("Player – error") { PlayerPreview(scenario: .error) }
#Preview("Player – large text") { PlayerPreview(scenario: .connectionLimit).dynamicTypeSize(.accessibility3) }
#endif
