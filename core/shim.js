'use strict';
/* The few names the shared modules expect around them (they were written for a web page). No page here: only the rules are used. */
var Store = { url: (n) => n, st: { sync: null } };
var window = this, document = { hidden: false, hasFocus: () => true };
