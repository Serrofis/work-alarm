import SwiftUI
import WidgetKit

@main
struct WorkAlarmWidgets: WidgetBundle {
    var body: some Widget {
        DialWidget()
        NextShiftWidget()
        TodayWidget()
        TasksWidget()
        WeekWidget()
        MonthWidget()
    }
}
