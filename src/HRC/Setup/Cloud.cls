/// Start-up method for a public deployment such as InterSystems Developer Cloud
/// (init method <code>SC:##class(HRC.Setup.Cloud).Init()</code>).
/// <p>The image ships with the Community Edition default password. So that the Management Portal of a
/// public demo is not open with <code>_SYSTEM</code> / <code>SYS</code>, the administrator accounts get a new password:
/// the value of the variable <code>HRC_ADMIN_PASSWORD</code>, or, with <code>HRC_LOCK_ADMIN=1</code>, a random one
/// that is not stored or shown anywhere. The cockpit page and its REST API do not need a login and keep working.</p>
/// <p>It also runs the briefing once, so the first visitor does not wait while IRIS prepares its SQL queries.</p>
Class HRC.Setup.Cloud
{

ClassMethod Init() As %Status
{
    set pw = $system.Util.GetEnviron("HRC_ADMIN_PASSWORD")
    set:(pw="")&&($system.Util.GetEnviron("HRC_LOCK_ADMIN")=1) pw = $translate($system.Encryption.Base64Encode($system.Encryption.GenCryptRand(24)), "+/=", "xyz")
    if pw = "" { do ..WarmUp()  quit $$$OK }
    set ns = $namespace, sc = $$$OK
    try {
        set $namespace = "%SYS"
        for user = "_SYSTEM", "SuperUser", "Admin" {
            continue:'##class(Security.Users).Exists(user)
            kill props
            set props("Password") = pw, props("ChangePassword") = 0, props("PasswordNeverExpires") = 1
            set sc1 = ##class(Security.Users).Modify(user, .props)
            set:$$$ISERR(sc1) sc = $system.Status.AppendStatus(sc, sc1)
        }
    } catch e { set sc = e.AsStatus() }
    set $namespace = ns
    do ..WarmUp()
    quit sc
}

ClassMethod WarmUp()
{
    try {
        do ##class(HRC.Briefing).Build()
        do ##class(HRC.Supply.Readiness).Slack(7)
        set req = ##class(%Net.HttpRequest).%New(), req.Server = "localhost", req.Port = 52773, req.Timeout = 60
        do req.Get("/api/holidayrush/v1/briefing")
    } catch e { }
}

}
