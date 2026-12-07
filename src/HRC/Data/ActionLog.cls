/// What Sam ticked off on the cockpit's list, per day. Stored in IRIS (not in the browser), so the
/// office PC, the tablet on the floor and the next shift see the same list.
Class HRC.Data.ActionLog Extends %Persistent
{

/// The real calendar day the action was ticked off (the list starts fresh every morning).
Property day As %Date [ Required ];

/// Area and reference of the action, e.g. "Humidity|HRC-HUM-LOADING-DOCK-20261210".
Property actionKey As %String(MAXLEN = 250) [ Required ];

Property area As %String(MAXLEN = 60);

Property title As %String(MAXLEN = 500);

Property ref As %String(MAXLEN = 200);

Property doneAt As %TimeStamp;

/// uid of the SCO Issue that was closed together with this action, if any.
Property issueClosed As %String(MAXLEN = 128);

Index DayKey On (day, actionKey) [ Unique ];

}
