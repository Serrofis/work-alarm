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
        LockScreenWidgets().body
    }
}

/// Apart, because a bundle can list only ten.
struct LockScreenWidgets: WidgetBundle {
    var body: some Widget {
        LockLineWidget()
        LockCircleWidget()
        LockWeekWidget()
        LockNextWidget()
        LiveCard()
        TimerCard()
        ListCard()
        ShoppingCard()
        LockScreenButtons().body
    }
}

struct LockScreenButtons: WidgetBundle {
    var body: some Widget {
        AddTaskControl()
        CalendarControl()
        TimerControl()
        TasksControl()
        ShoppingControl()
    }
}
