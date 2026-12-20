// Two panels that carry a Raspberry Pi 5 in an Argon NEO 5 case and a KrakenSDR side by side on the
// MOLLE webbing inside a ruck. Their backs are flat: nothing is mounted there.
//
// Pi panel (left) and KrakenSDR panel (right): antenna sockets up, all the plugs down, the Pi's power
//   socket to the left with a 90-degree plug. A short USB-A to USB-C cable with 90-degree plugs joins
//   the two, passing in front of the KrakenSDR's power plug. They are separate, so each fits a small
//   printer; in a narrow ruck they can go one above the other, with a longer cable.
// Guards: each stands on four posts and keeps cloth and kit off. The Pi's has a 40 mm fan that blows
//   warm air out of the top. Use a 5 V fan with a USB plug: the case covers the Pi's pins.
// The USB power bank rides loose, at the bottom of the ruck or in a side pouch.
// 25 mm MOLLE straps go through the slots at the top and bottom: one column on the Pi panel, two on the
// KrakenSDR panel, placed so that the panels sit side by side (columns are 38.1 mm apart).
// 25 mm straps hold the cases too. They come up through slots under each case and wrap around it.
//
// part = "pi_plate", "pi_guard", "kraken_plate", "kraken_guard": laid out for printing, no supports.
// part = "both_plate", "both_guard": the same two panels joined into one, for a bed of 300 mm or more.
// part = "view": everything as it goes together; "open": the same without the guards. Not for printing.
//
// The KrakenSDR's sizes come from KrakenRF's drawings, and its panel fits both of its cases: the older,
// plain one and the newer one with two horns beside the antenna sockets. The Argon case's size (n_w,
// n_l, n_h) was measured on a real one; its sockets were placed from a photo.

part = "view";
only = "";            // in the views, draw just this colour

k_l = 177.3;          // KrakenSDR: length (across), width with and without its two horns, height
k_w = 113.5;
k_b = 104.5;
k_h = 21.5;
sma_x = [-57.5, -29.6, -1.7, 26.3, 54.2];       // its sockets, from the middle
usb_x = [-62.9, -32];                           // power, data
n_w = 71.25;          // Argon NEO 5 case: width (across), length (up), height
n_l = 94.65;
n_h = 30.25;
n_usb = [34.4, 52.3];  // middles of its USB sockets, from the left; and of its power socket, from the top
n_pwr = 17.5;
elbow = 19.5;          // how far a 90-degree plug sticks out of its socket

kw = 188.3;           // KrakenSDR panel: width
h = 162;              // both: height
between = 1.5;        // from one to the other
t = 4;
gap = 47;             // plate to guard: the tallest part and the fan must fit
guard_t = 3;
clear = 0.8;          // play around the cases
lift = 4;             // air under the cases; the straps and the fan's cable pass here
nx = elbow + 1.5;     // the Argon case's lower left corner; left of it, the 90-degree power plug
kx = 5.5;             // the KrakenSDR's
pw = nx + n_w + 5.5;  // Pi panel: width
up = 32;              // both cases' lower edge: room for plugs
strap = 27;           // slots, for 25 mm strap
slot = 4.5;
fan_x = pw / 2;
n_strap = [28];       // lower ends of the strap slots, up from the case's lower edge: clear of the
k_strap = [4.5, 73.5];                          // Argon's fins and of the KrakenSDR's own fan
k_molle = [37, 151.3];                          // centres of the MOLLE strap slots; on the Pi panel,
p_molle = [pw + between + k_molle[0] - 76.2];   // two webbing columns further left
$fn = 48;

function posts(w) = [[8, 8], [w - 8, 8], [8, h - 8], [w - 8, h - 8]];
module outline(w, r = 8) { offset(r) translate([r, r]) square([w - 2 * r, h - 2 * r]); }
module air(x, y, wd, ln) { translate([x, y]) offset(2.5) offset(-2.5) square([wd, ln]); }

// Slots for a case's straps, just inside its left and right edges, and for the MOLLE straps
module slots(x, wd, ys, molle) {
    for (y = ys, sx = [x + 1.5, x + wd - 1.5 - slot]) translate([sx, up + y]) square([slot, strap]);
    for (m = molle, y = [4.5, h - 4.5 - slot]) translate([m - strap / 2, y]) square([strap, slot]);
}

// Corner stops: L-shaped, so that the ends stay free for plugs. `leg` is their length up the panel.
module stops(x, wd, ln, leg, ledge, top = true) {
    for (sx = [0, 1], sy = [0, 1])
        translate([sx ? x + wd + clear : x - clear, sy ? up + ln + clear : up - clear, t - 1])
            mirror([sx, 0]) mirror([0, sy]) translate([-3, -3]) {
                cube([3, leg, lift + 11]);
                if (top || sy == 0) cube([11, 3, lift + 11]);
                cube([11, ledge, lift + 1]);                                // ledge it rests on
            }
}

// A plate with a stiffening rim and seats for the guard's posts. Children: 2D openings, then 3D parts,
// then where to cut the rim.
module base(w) {
    difference() {
        union() {
            linear_extrude(t) difference() { outline(w); children(0); }
            difference() {
                linear_extrude(t + 5) difference() { outline(w); offset(-3) outline(w); }
                children(2);
            }
            for (p = posts(w)) translate(p) cylinder(d = 12.8, h = t);
            children(1);
        }
        for (p = posts(w)) translate([p[0], p[1], -1]) {
            cylinder(d = 4.5, h = 30);
            cylinder(d1 = 11, d2 = 4.5, h = 4);                             // M4 countersunk, from the back
            translate([0, 0, 1 + t]) cylinder(d = 12.8, h = 20);            // seat for the post
        }
    }
}

module pi_plate() base(pw) {
    union() {
        slots(nx, n_w, n_strap, p_molle);
        for (i = [0 : 4]) air(nx + 9.5 + i * 12, up + 10, 6, 76);
        for (x = [17, 27, 72, 82]) translate([x, 17]) square([3, 8]);       // cable ties
    }
    stops(nx, n_w, n_l, 9, 8);
    translate([fan_x - 26, h - 10, t]) cube([52, 20, 20]);                  // no rim at the fan wall
}

module kraken_plate() base(kw) {
    union() {
        slots(kx, k_l, k_strap, k_molle);
        for (i = [0 : 9], y = [8, 70]) air(kx + 13 + i * 16, up + y, 8, 27);
        for (x = [24, 37, 70, 80]) translate([x, 13]) square([3, 8]);       // cable ties
    }
    union() {
        stops(kx, k_l, k_b, 7.5, 7.5, false);
        // its upper stops stand between the horns and the outer antenna sockets
        for (x = [-74, 62.5]) translate([kx + k_l / 2 + x, up + k_b + clear, t - 1])
            cube([x < 0 ? 6 : 11.5, 3, lift + 11]);
        for (x = [28, 84.7, 141.3]) translate([kx + x, up + 38, t - 1]) cube([8, 28, lift + 1]);
    }
    union() {                                       // lower where a MOLLE strap passes under plugs
        translate([22, h - 10, t + 2]) cube([144, 20, 20]);
        translate([22, -10, t + 2]) cube([30, 20, 20]);
    }
}

module hexes(w) {
    for (i = [0 : ceil(w / 15.6)], j = [0 : 10])
        translate([i * 15.6, j * 18 + (i % 2) * 9]) circle(d = 17.2, $fn = 6);
}

// Drawn as it stands: posts down to z = 0 (the top of the plate), lattice at z = gap
module guard(w, fan = false) {
    difference() {
        union() {
            translate([0, 0, gap]) linear_extrude(guard_t) difference() {
                outline(w);
                intersection() { offset(-7) outline(w); difference() {
                    hexes(w);
                    for (p = posts(w)) translate(p) circle(d = 20);
                } }
            }
            for (p = posts(w)) translate(p) cylinder(d = 12, h = gap + 1);
            if (fan) {                                                      // fan wall; a strap passes below
                translate([fan_x - 25, h - 3, 3.5]) cube([50, 3, gap - 2.5]);
                for (x = [fan_x - 25, fan_x + 22]) translate([x, h, gap]) rotate([90, 0, -90]) mirror([0, 0, 1])
                    linear_extrude(3) polygon([[0, 0.1], [12, 0.1], [0, -12]]);
            }
        }
        for (p = posts(w)) translate([p[0], p[1], -1]) cylinder(d = 5.6, h = 13); // M4 heat-set insert
        if (fan) translate([fan_x, h + 1, 24]) rotate([90, 0, 0]) {
            difference() {
                cylinder(d = 38, h = 5);
                cylinder(d = 12, h = 5);
                for (a = [45, 135]) rotate(a) translate([-20, -1.2, 0]) cube([40, 2.4, 5]);
            }
            for (x = [-16, 16], y = [-16, 16]) translate([x, y, 0]) cylinder(d = 3.4, h = 5);
        }
    }
}

// ---- stand-ins for the parts they carry ----
module c(n) { if (only == "" || only == n) color(n) children(); }
module kraken() translate([kx, up, t + lift + 0.02]) {
    c("#30343a") { cube([k_l, k_b, k_h - 6]); cube([k_l, 14, k_h]); translate([0, k_b - 14, 0]) cube([k_l, 14, k_h]);
        for (i = [0 : 10]) translate([0, 17 + i * 7, 0]) cube([k_l, 1.6, k_h]);
        for (x = [0, 1]) translate([x * k_l, k_b - 1, 0]) mirror([x, 0]) linear_extrude(k_h)
            polygon([[0, 0], [13.2, 0], [13.2, 1], [8, 5], [5, k_w - k_b + 1], [0, k_w - k_b + 1]]);
        for (x = [7.35, 169.95], y = [7.85, 96.65]) translate([x, y, -2.4]) cylinder(d = 5.6, h = 3); } // screw heads
    c("#4a5058") translate([k_l / 2, 52.2, k_h - 8]) { difference() {
            translate([-20, -20, 0]) cube([40, 40, 10.5]); cylinder(r = 18.5, h = 20); }
        cylinder(r = 8, h = 9); for (a = [0 : 60 : 300]) rotate(a) translate([5, -2.5, 0]) cube([12.5, 5, 7]);
        for (a = [45, 135]) rotate(a) translate([-19, -0.8, 11]) cube([38, 1.6, 1.5]);
        for (r = [9, 15]) translate([0, 0, 11]) difference() { cylinder(r = r, h = 1.5); translate([0, 0, -1]) cylinder(r = r - 1.4, h = 4); } }
    c("#d8b24a") for (x = sma_x) translate([k_l / 2 + x, k_b - 1, 5.3]) rotate([-90, 0, 0]) cylinder(d = 6.2, h = 9);
    c("#c8ccd0") for (x = usb_x) translate([k_l / 2 + x - 5.1, -0.4, 2.3]) cube([10.2, 3, 3.7]);
    c("white") translate([34, 52, k_h]) linear_extrude(0.4) text("KrakenSDR", size = 8, halign = "center", valign = "center");
}
module neo5() translate([nx, up, t + lift + 0.02]) {
    c("#222") difference() { translate([1, 0, 0]) cube([n_w - 2, n_l, n_h]); translate([14, -1, n_h - 5]) cube([43, 21, 9]); }
    c("#222") translate([0, 1, 0]) cube([n_w, n_l - 2, 16]);
    c("#4a5058") for (i = [0 : 6]) translate([16.5 + i * 6, 0.2, n_h - 8]) cube([2, 19.5, 7]);
    c("#c8ccd0") { for (x = n_usb) translate([x - 7, -1.5, 9.6]) cube([14, 3, 16]);
        translate([7.5, -1.5, 9.6]) cube([16, 3, 13.5]); translate([-0.5, n_l - n_pwr - 4.5, 9.6]) cube([3, 9, 3.4]); }
    c("white") translate([63, 78, n_h]) rotate(90) linear_extrude(0.4) text("neo", size = 7, halign = "center");
}
module wrap(x, wd, ht, ys) for (y = ys) translate([x - 2.2, up + y + 1, 0]) {
    difference() { translate([0, 0, t + 0.6]) cube([wd + 4.4, 25, lift + ht + 1.6]);
        translate([1.9, -1, t + 2.4]) cube([wd + 0.6, 27, lift + ht - 2]);
        translate([8.2, -1, 0]) cube([wd - 12, 27, t + lift]); }
    for (s = [4.6, wd - 2]) translate([s, 0, 1]) cube([1.8, 25, t + 1]); }
module pi_kit() { neo5(); c("#d9772b") wrap(nx, n_w, n_h, n_strap);
    c("#1b1b1b") translate([fan_x, h - 3.02, t + 24]) rotate([90, 0, 0]) difference() {
        translate([-20, -20, 0]) cube([40, 40, 10]); translate([0, 0, -1]) cylinder(d = 37, h = 12); } }
module kraken_kit() { kraken(); c("#d9772b") wrap(kx, k_l, k_h, k_strap); }

// Room that the plugs need: 90-degree ones for the Pi's power and at both ends of the data cable
module pi_plugs() {
    translate([nx - elbow, up + n_l - n_pwr - 16, t + lift + 7.3]) cube([elbow, 21, 8]);
    translate([nx - elbow, up + n_l - n_pwr - 40, t + lift + 7.3]) cube([8.6, 25, 8]);    // the cable's own plug
    for (x = n_usb) translate([nx + x - 8, up - elbow, t + lift + 9.6]) cube([16, elbow - 0.1, 8]);
}
module kraken_plugs() {
    for (x = sma_x) translate([kx + k_l / 2 + x, up + k_b + 3, t + lift + 5.3]) rotate([-90, 0, 0]) cylinder(d = 9.3, h = 25);
    translate([kx + k_l / 2 + usb_x[0] - 6.2, up - 27, t + lift + 0.6]) cube([12.4, 27, 7]);
    translate([kx + k_l / 2 + usb_x[1] - 6.2, up - elbow, t + lift + 0.6]) cube([12.4, elbow, 7]);
}

// The gap between the two panels and the notches at their corners, to make one panel of them
module joint() difference() {
    translate([pw - 9, 0]) square([between + 18, h]);
    offset(-0.2) outline(pw);
    translate([pw + between, 0]) offset(-0.2) outline(kw);
}
module both_plate() { pi_plate(); translate([pw + between, 0]) kraken_plate(); linear_extrude(t + 5) joint(); }
module both_guard() { guard(pw, true); translate([pw + between, 0]) guard(kw);
    translate([0, 0, gap]) linear_extrude(guard_t) joint(); }

module flip() translate([0, h, gap + guard_t]) rotate([180, 0, 0]) children();
if (part == "pi_plate") pi_plate();
else if (part == "kraken_plate") kraken_plate();
else if (part == "pi_guard") flip() guard(pw, true);
else if (part == "kraken_guard") flip() guard(kw);
else if (part == "both_plate") both_plate();
else if (part == "both_guard") flip() both_guard();
else if (part == "pi_clash") intersection() {                               // both must come out empty
    union() { pi_plate(); translate([0, 0, t]) guard(pw, true); }
    union() { pi_kit(); pi_plugs(); } }
else if (part == "kraken_clash") intersection() {
    union() { kraken_plate(); translate([0, 0, t]) guard(kw); }
    union() { kraken_kit(); kraken_plugs(); } }
else {
    c("#8a8f6a") { pi_plate(); translate([pw + between, 0]) kraken_plate(); }
    pi_kit(); translate([pw + between, 0]) kraken_kit();
    if (part != "open") c("#b9bd9c") translate([0, 0, t]) { guard(pw, true); translate([pw + between, 0]) guard(kw); }
}
