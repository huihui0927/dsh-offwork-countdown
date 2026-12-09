/**
 * Host half of the off-work countdown bundle.
 *
 * The countdown itself lives entirely in the browser: the composer-dock widget
 * reads the saved start time from localStorage, so the Host has nothing to
 * compute or persist. This file exists because a bundle row must resolve to a
 * module.
 */
export function apply() {}
