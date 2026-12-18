/// Task 2: "First-Expired, First-Out" lot picking.
/// <p>For an item, returns the in-stock lot that expires next, skipping lots that are already
/// expired and lots that expire too soon to ship (by default within 21 days of the ship date).
/// It also tells Sam WHY each other lot was skipped, so the warehouse team can act on them
/// (mark down, donate, write off) instead of just not shipping them.</p>
Class HRC.Lots.Picker
{

/// Main entry. <var>item</var> is a product uid (e.g. PART004) or its exact name.
/// <var>asOf</var> is the ship date (YYYY-MM-DD, default = snapshot date).
/// <var>minDays</var>: a lot must still be good for MORE than this many days after the ship date.
/// <var>location</var>: restrict to one site (default = all sites).
/// <var>qty</var>: optional quantity to pick; the answer then also lists the lots to pick from, in order.
ClassMethod NextLot(item As %String, asOf As %String = "", minDays As %String = "", location As %String = "", qty As %Numeric = "") As %DynamicObject
{
    set asOf = $select(asOf="":##class(HRC.Util.Config).AsOf(), 1:asOf)
    set minDays = $select(minDays="":##class(HRC.Util.Config).MinShelfDays(), 1:+minDays)
    set asOfH = ##class(HRC.Util.Config).ToH(asOf)
    if asOfH = "" quit {"error":"asOf must be a date in YYYY-MM-DD format", "status":400}
    if (minDays < 0) quit {"error":"minDays must be zero or positive", "status":400}

    // resolve the item (uid or name)
    set product = ..FindProduct(item)
    if product = "" quit {"error":("Unknown item: "_item), "status":404}

    set cutoffH = asOfH + minDays
    set result = {
        "item": ($list(product,1)), "itemName": ($list(product,2)),
        "asOf": (asOf), "minShelfLifeDays": (minDays),
        "rule": ("Skips lots with no stock, lots with no expiration date, lots already expired on "_asOf_", and lots expiring on or before "_##class(HRC.Util.Config).FromH(cutoffH)_" (within "_minDays_" days of shipping)."),
        "nextLot": null, "eligibleLots": [], "skippedLots": [], "eligibleQuantity": 0
    }
    set sql = "SELECT uid, siteLocationId, quantity, quantityUom, expirationDate, lotNumber FROM SC_Data.ProductInventory "_
              "WHERE productId = ? "_$select(location'="":"AND siteLocationId = ? ", 1:"")_
              "ORDER BY expirationDate, uid"
    if location '= "" {
        set rs = ##class(%SQL.Statement).%ExecDirect(, sql, $list(product,1), location)
    } else {
        set rs = ##class(%SQL.Statement).%ExecDirect(, sql, $list(product,1))
    }
    set eligibleQty = 0, toPick = $select(qty="":"", 1:+qty), pickPlan = []
    while rs.%Next() {
        set lot = {
            "lotId": (rs.%Get("uid")), "lotNumber": (rs.%Get("lotNumber")),
            "location": (rs.%Get("siteLocationId")),
            "quantity": (+rs.%Get("quantity")), "uom": (rs.%Get("quantityUom")),
            "expirationDate": ($piece(rs.%Get("expirationDate"), " ", 1))
        }
        set expH = ##class(HRC.Util.Config).ToH(rs.%Get("expirationDate"))
        if expH '= "" do lot.%Set("daysToExpiry", expH - asOfH)
        if lot.quantity <= 0 {
            do lot.%Set("reason", "no stock")
            do result.skippedLots.%Push(lot)
        } elseif expH = "" {
            // no expiration recorded: for food we cannot show it will still be good on the shelf, so it is not shipped
            do lot.%Set("reason", "no expiration date recorded: check the lot before it can ship")
            do result.skippedLots.%Push(lot)
        } elseif expH < asOfH {
            do lot.%Set("reason", "expired")
            do result.skippedLots.%Push(lot)
        } elseif expH <= cutoffH {
            do lot.%Set("reason", "expires within "_minDays_" days of shipping")
            do result.skippedLots.%Push(lot)
        } else {
            do result.eligibleLots.%Push(lot)
            set eligibleQty = eligibleQty + lot.quantity
        }
    }
    // dated lots are already in expiration order; undated ones were appended where SQL put them
    // (NULLs sort first in IRIS), so move them to the end.
    set ordered = [], undated = []
    set it = result.eligibleLots.%GetIterator()
    while it.%GetNext(, .l) { if l.expirationDate = "" { do undated.%Push(l) } else { do ordered.%Push(l) } }
    set it = undated.%GetIterator()
    while it.%GetNext(, .l) { do ordered.%Push(l) }
    set result.eligibleLots = ordered
    set result.eligibleQuantity = eligibleQty
    if ordered.%Size() > 0 { set result.nextLot = ordered.%Get(0) }
    else { set result.message = "No lot of "_$list(product,2)_" can be shipped: every lot in stock is expired or expires within "_minDays_" days." }

    if toPick '= "" {
        set remaining = toPick, it = ordered.%GetIterator()
        while (remaining > 0) && it.%GetNext(, .l) {
            set take = $select(l.quantity < remaining:l.quantity, 1:remaining)
            do pickPlan.%Push({"lotId":(l.lotId), "location":(l.location), "pick":(take), "expirationDate":(l.expirationDate)})
            set remaining = remaining - take
        }
        set result.pickPlan = pickPlan
        set result.requestedQuantity = toPick
        set result.shortfall = $select(remaining > 0:remaining, 1:0)
    }
    quit result
}

/// $lb(uid, name) of a product found by uid or by name (case-insensitive), or "".
ClassMethod FindProduct(item As %String) As %List
{
    quit:item="" ""
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT TOP 1 uid, name FROM SC_Data.Product WHERE uid = ? OR UPPER(name) = UPPER(?)", item, item)
    if rs.%Next() quit $listbuild(rs.%Get("uid"), rs.%Get("name"))
    // inventory may reference items that are not in the product master
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT TOP 1 productId FROM SC_Data.ProductInventory WHERE productId = ?", item)
    if rs.%Next() quit $listbuild(item, item)
    quit ""
}

/// Inventory health at the warehouse: how much stock is expired, expiring soon, or fine.
/// Used by the dashboard ("% expiring inventory").
ClassMethod ExpiryHealth(asOf As %String = "", minDays As %String = "", location As %String = "") As %DynamicObject
{
    set asOf = $select(asOf="":##class(HRC.Util.Config).AsOf(), 1:asOf)
    set minDays = $select(minDays="":##class(HRC.Util.Config).MinShelfDays(), 1:+minDays)
    set asOfH = ##class(HRC.Util.Config).ToH(asOf), cutoffH = asOfH + minDays
    set tot = 0, exp = 0, soon = 0, lotsExp = 0, lotsSoon = 0, byItem = {}
    set sql = "SELECT i.productId, p.name, i.quantity, i.expirationDate FROM SC_Data.ProductInventory i "_
              "LEFT JOIN SC_Data.Product p ON p.uid = i.productId WHERE i.quantity > 0"_$select(location'="":" AND i.siteLocationId = ?", 1:"")
    set rs = $select(location'="":##class(%SQL.Statement).%ExecDirect(, sql, location), 1:##class(%SQL.Statement).%ExecDirect(, sql))
    while rs.%Next() {
        set q = +rs.%GetData(3), expH = ##class(HRC.Util.Config).ToH(rs.%GetData(4)), pid = rs.%GetData(1)
        set tot = tot + q
        if '$isobject(byItem.%Get(pid)) do byItem.%Set(pid, {"item":(pid), "itemName":(rs.%GetData(2)), "total":0, "expired":0, "expiringSoon":0})
        set e = byItem.%Get(pid), e.total = e.total + q
        if expH = "" continue
        if expH < asOfH { set exp = exp + q, lotsExp = lotsExp + 1, e.expired = e.expired + q }
        elseif expH <= cutoffH { set soon = soon + q, lotsSoon = lotsSoon + 1, e.expiringSoon = e.expiringSoon + q }
    }
    set items = [], it = byItem.%GetIterator()
    while it.%GetNext(, .e) {
        set e.atRiskPct = $select(e.total:+$fnumber((e.expired + e.expiringSoon) / e.total * 100, , 1), 1:0)
        do items.%Push(e)
    }
    quit {
        "asOf": (asOf), "minShelfLifeDays": (minDays),
        "totalQuantity": (tot), "expiredQuantity": (exp), "expiringSoonQuantity": (soon),
        "expiredLots": (lotsExp), "expiringSoonLots": (lotsSoon),
        "expiringPct": ($select(tot:+$fnumber((exp + soon) / tot * 100, , 1), 1:0)),
        "expiredPct": ($select(tot:+$fnumber(exp / tot * 100, , 1), 1:0)),
        "expiringSoonPct": ($select(tot:+$fnumber(soon / tot * 100, , 1), 1:0)),
        "items": (items)
    }
}

}
