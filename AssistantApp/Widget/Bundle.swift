import SwiftUI
import WidgetKit

@main
struct AssistantWidgets: WidgetBundle {
    var body: some Widget {
        LiveCardWidget()
        AssistantWidget()
        AssistantSmallWidget()
        AssistantTalkWidget()
        AssistantLineWidget()
        AssistantControl()
    }
}
