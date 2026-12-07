/// Start-up method for a public deployment such as InterSystems Developer Cloud
/// (init method <code>SC:##class(HRC.Setup.Cloud).Init()</code>).
/// <p>The image ships with the Community Edition default password. When the variable
/// <code>HRC_ADMIN_PASSWORD</code> is set, the administrator accounts get that password, so the
/// Management Portal of a public demo is not open with <code>_SYSTEM</code> / <code>SYS</code>.
/// The cockpit page and its REST API do not need a login and keep working.</p>
Class HRC.Setup.Cloud
{

ClassMethod Init() As %Status
{
    set pw = $system.Util.GetEnviron("HRC_ADMIN_PASSWORD")
    quit:pw="" $$$OK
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
    quit sc
}

}
