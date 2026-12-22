import SwiftUI
import WidgetKit

@main
struct WorkAlarmWidgets: WidgetBundle {
    var body: some Widget {
        FrontPageWidget()
        NewsWidget()
        DialWidget()
        NextShiftWidget()
        TodayWidget()
        TasksWidget()
        WeekWidget()
        MonthWidget()
    }
}
