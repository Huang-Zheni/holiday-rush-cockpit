/// Dashboard setup. The main dashboard is the web page served at /holidayrush/ (web/index.html),
/// which reads the REST API and SCO's KPI values.
Class HRC.Setup.Dashboard
{

ClassMethod Install() As %DynamicObject
{
    quit {"dashboard":"/holidayrush/index.html", "api":"/api/holidayrush/v1/briefing"}
}

}
