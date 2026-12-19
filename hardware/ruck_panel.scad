// Panel that carries a KrakenSDR and a Raspberry Pi 5 in an Argon NEO 5 case, and a tray for a USB
// power bank, on the MOLLE webbing inside a ruck. The backs are flat: nothing is mounted on them.
//
// Panel: the KrakenSDR on the left, sockets up and down; the Pi at the lower right, USB up, power
//   to the right; above it, room for plugs.
// Guard: stands on four posts and keeps cloth and kit off the electronics. Its 40 mm fan, above
//   the Pi, blows warm air out of the top. Use a 5 V fan with a USB plug: the case covers the
//   Pi's pins.
// Tray: the power bank. It hangs below the panel, or anywhere else there is webbing.
// Panel and tray have slots for three 25 mm MOLLE straps, two webbing columns (76.2 mm) apart.
//
// part = "plate", "guard" or "tray": laid out for printing, no supports, on a 220 x 220 mm bed.
// part = "view": everything as it goes together; "open": the same without the guard. Not for
//   printing.
//
// MEASURE YOUR KRAKENSDR FIRST and set k_w, k_l, k_h. Sellers disagree on its size:
// 177 x 112.3 x 25.9 mm or 160 x 120 x 20 mm. Measure the Argon case too (n_w, n_l, n_h): its size
// here is also a seller's. Keep the Pi's strap off its air vents.

part = "view";
only = "";            // in the views, draw just this colour

k_w = 112.3;          // KrakenSDR: width, length (up the panel), height
k_l = 177;
k_h = 25.9;
k_holes = [];         // its bottom M3 holes as [x, y] from its lower left corner, once measured
bank = [162, 57, 50]; // power bank: Anker Prime 27,650 mAh; the 737 (24,000 mAh) is 156 x 55 x 50

w = 216;              // panel
h = 215;
t = 4;
n_w = 73;             // Argon NEO 5 case: width, length (up the panel), height
n_l = 97;
n_h = 33;
n_holes = [];         // its wall-mount holes as [x, y], once measured
gap = 47;             // plate to guard: the tallest part and the fan must fit
guard_t = 3;
clear = 0.8;          // play around the KrakenSDR
lift = 4;             // air under it
kx = 10.5;            // its lower left corner
ky = 19;
nx = 130.8;           // the Argon case's lower left corner
ny = 15;
strap = 27;           // slots, for 25 mm strap
slot = 4.5;
fan_x = 172;
posts = [[8, 8], [w - 8, 8], [8, h - 8], [w - 8, h - 8]];
$fn = 48;

k_strap_y = [46, 136];       // lower ends of the KrakenSDR strap slots
n_strap_y = 76;              // and of the Argon strap slots
molle_x = [for (i = [-1 : 1]) w / 2 + i * 76.2];         // centres of the MOLLE strap slots

// The tray: bank straps sit between the MOLLE straps, so the slots share two rows
tray_h = bank[1] + 2 * clear + 21;
bank_x = 8;
bank_y = (tray_h - bank[1]) / 2;
bank_strap_x = [for (i = [-0.5, 0.5]) w / 2 + i * 76.2];
tray_y = -25 - tray_h;                                   // where the views hang it

module outline(r = 8, h = h) { offset(r) translate([r, r]) square([w - 2 * r, h - 2 * r]); }
module hslot(x, y) { translate([x, y]) square([strap, slot]); }
module vslot(x, y) { translate([x, y]) square([slot, strap]); }

module openings() {
    for (y = k_strap_y) { vslot(kx - clear - slot - 0.7, y); vslot(kx + k_w + clear + 0.7, y); }
    vslot(nx - clear - slot - 0.7, n_strap_y); vslot(nx + n_w + clear + 0.7, n_strap_y);
    for (x = molle_x, y = [4.5, h - 4.5 - slot]) hslot(x - strap / 2, y);
    // accessory straps or cable ties, either side of the upper right bay
    for (x = [135, 201], y = [122, 140, 158, 176]) translate([x, y]) square([3, 9]);
    // air under the KrakenSDR and the Pi
    for (v = [[30, 30], [68, 32], [119, 45]], i = [0 : 5]) translate([kx + 14 + i * 16, v[0]])
        offset(3) offset(-3) square([8, v[1]]);
    for (i = [0 : 4]) translate([nx + 12 + i * 11, ny + 14]) offset(2.4) offset(-2.4) square([6, 62]);
}

// Corner stops: L-shaped, so that the ends stay free for plugs. `leg` is their length up the panel.
module stops(x, y, wd, ln, leg) {
    for (sx = [0, 1], sy = [0, 1])
        translate([sx ? x + wd + clear : x - clear, sy ? y + ln + clear : y - clear, t - 1])
            mirror([sx, 0]) mirror([0, sy]) translate([-3, -3]) {
                cube([3, leg, lift + 11]);
                cube([11, 3, lift + 11]);
                cube([11, min(leg, 16), lift + 1]);                         // ledge it rests on
            }
}

module plate() {
    difference() {
        union() {
            linear_extrude(t) difference() { outline(); openings(); }
            // stiffening rim, open at the top right for the fan wall
            difference() {
                linear_extrude(t + 5) difference() { outline(); offset(-3) outline(); }
                translate([fan_x - 26, h - 10, t]) cube([52, 20, 20]);
            }
            for (p = posts) translate(p) cylinder(d = 12.8, h = t);
            stops(kx, ky, k_w, k_l, 22);
            for (x = [kx + 2, kx + k_w - 12]) translate([x, ky + k_l / 2 - 8, t - 1]) cube([10, 16, lift + 1]);
            stops(nx, ny, n_w, n_l, 10);
        }
        for (p = posts) translate([p[0], p[1], -1]) {
            cylinder(d = 4.5, h = 30);
            cylinder(d1 = 11, d2 = 4.5, h = 4);                             // M4 countersunk, from the back
            translate([0, 0, 1 + t]) cylinder(d = 12.8, h = 20);            // seat for the post
        }
        for (p = k_holes) translate([kx + p[0], ky + p[1], -1]) cylinder(d = 3.4, h = 30);
        for (p = n_holes) translate([nx + p[0], ny + p[1], -1]) cylinder(d = 3.4, h = 30);
    }
}

module tray() {
    difference() {
        union() {
            linear_extrude(t) outline(h = tray_h);
            linear_extrude(t + 5) difference() { outline(h = tray_h); offset(-3) outline(h = tray_h); }
            // corner stops: the ends stay open for the plugs
            for (sx = [0, 1], sy = [0, 1])
                translate([bank_x + (sx ? bank[0] + clear : -clear), bank_y + (sy ? bank[1] + clear : -clear), t - 1])
                    mirror([sx, 0]) mirror([0, sy]) translate([-3, -3]) {
                        cube([3, 11, 16]);
                        cube([14, 3, 16]);
                    }
        }
        translate([0, 0, -1]) linear_extrude(t + 2) {
            for (x = concat(molle_x, bank_strap_x), y = [4.5, tray_h - 4.5 - slot]) hslot(x - strap / 2, y);
            for (i = [0 : 7]) translate([20 + i * 18, bank_y + 8]) offset(3) offset(-3) square([8, bank[1] - 16]);
        }
    }
}

module hexes() {
    for (i = [0 : 13], j = [0 : 15])
        translate([i * 15.6, j * 18 + (i % 2) * 9]) circle(d = 17.2, $fn = 6);
}

// Drawn as it stands: posts down to z = 0 (the top of the plate), lattice at z = gap
module guard() {
    difference() {
        union() {
            translate([0, 0, gap]) linear_extrude(guard_t) {
                difference() {
                    outline();
                    intersection() { offset(-8) outline(); difference() {
                        hexes();
                        for (p = posts) translate(p) circle(d = 20);
                    } }
                }
            }
            for (p = posts) translate(p) cylinder(d = 12, h = gap + 1);
            // fan wall
            translate([fan_x - 25, h - 3, 1]) cube([50, 3, gap]);
            for (x = [fan_x - 25, fan_x + 22]) translate([x, h, gap]) rotate([90, 0, -90]) mirror([0, 0, 1])
                linear_extrude(3) polygon([[0, 0.1], [12, 0.1], [0, -12]]);
        }
        for (p = posts) translate([p[0], p[1], -1]) cylinder(d = 5.6, h = 13); // M4 heat-set insert
        translate([fan_x, h + 1, 24]) rotate([90, 0, 0]) {
            difference() {
                cylinder(d = 38, h = 5);
                cylinder(d = 12, h = 5);
                for (a = [45, 135]) rotate(a) translate([-20, -1.2, 0]) cube([40, 2.4, 5]);
            }
            for (x = [-16, 16], y = [-16, 16]) translate([x, y, 0]) cylinder(d = 3.4, h = 5);
        }
    }
}

// ---- stand-ins for the parts it carries ----
module c(n) { if (only == "" || only == n) color(n) children(); }
module kraken() translate([kx, ky, t + lift + 0.02]) {
    c("#30343a") cube([k_w, k_l, k_h]);
    c("#4a5058") for (i = [0 : 12]) translate([6 + i * 8, 12, k_h]) cube([3, k_l - 24, 0.8]);
    c("#d8b24a") for (i = [0 : 4]) translate([16 + i * 20, k_l, k_h / 2]) rotate([-90, 0, 0]) cylinder(d = 6.2, h = 10);
    c("white") translate([k_w / 2, k_l / 2, k_h + 0.8]) linear_extrude(0.4) rotate(90)
        text("KrakenSDR", size = 8, halign = "center", valign = "center");
}
module neo5() translate([nx + n_w, ny, t + lift + 0.02]) rotate(90) {
    c("#222") { cube([n_l, n_w, 5]); translate([1, 1, 5]) cube([n_l - 2, n_w - 2, n_h - 8]); }
    c("#4a5058") for (i = [0 : 12]) translate([8, 7 + i * 4.8, n_h - 3]) cube([n_l - 30, 2, 3]);
    c("#c8ccd0") { for (b = [48, 30]) translate([n_l - 1.5, b, 9.6]) cube([3, 14, 16]);
        translate([n_l - 1.5, 10, 9.6]) cube([3, 16, 13.5]); translate([13, -0.5, 9.6]) cube([9, 3, 3.4]); }
}
module straps() c("#d9772b") {
    for (y = k_strap_y) translate([kx - 5.5, y + 1, t - 1]) difference() {
        cube([k_w + 11, 25, lift + k_h + 4]); translate([1.8, -1, -1]) cube([k_w + 7.4, 27, lift + k_h + 3.2]); }
    translate([nx - 3.8, n_strap_y + 1, t - 1]) difference() {
        cube([n_w + 7.6, 25, lift + n_h + 3]); translate([1.8, -1, -1]) cube([n_w + 4, 27, lift + n_h + 2.2]); }
    for (x = bank_strap_x) translate([x - 12.5, tray_y + 5, t - 5.5]) difference() {
        cube([25, tray_h - 10, bank[2] + 7.5]);
        translate([-1, 1.8, 1.8]) cube([27, tray_h - 13.6, bank[2] + 3.8]); }
}
module battery() c("#39506b") translate([bank_x, tray_y + bank_y, t + 0.02]) cube(bank);
module fan() c("#1b1b1b") translate([fan_x, h - 3.02, t + 24]) rotate([90, 0, 0]) difference() {
    translate([-20, -20, 0]) cube([40, 40, 10]); translate([0, 0, -1]) cylinder(d = 37, h = 12); }
module kit() { kraken(); neo5(); straps(); battery(); fan(); }

if (part == "plate") plate();
else if (part == "guard") translate([0, h, gap + guard_t]) rotate([180, 0, 0]) guard();
else if (part == "tray") tray();
else if (part == "clash") intersection() {          // must come out empty
    union() { plate(); translate([0, 0, t]) guard(); translate([0, tray_y, 0]) tray(); }
    union() { kraken(); neo5(); battery(); fan(); } }
else { c("#8a8f6a") { plate(); translate([0, tray_y, 0]) tray(); } kit(); if (part != "open") c("#b9bd9c") translate([0, 0, t]) guard(); }
