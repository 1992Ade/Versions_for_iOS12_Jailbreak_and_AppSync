// ___chkstk_darwin for iOS 12.
//
// Code compiled for iOS 13 or later calls ___chkstk_darwin before a large
// stack allocation, to touch the stack one page at a time (protection against
// "stack clash"). libSystem only has it from iOS 13, so on iOS 12 dyld refused
// to load GeckoView ("Symbol not found: ___chkstk_darwin", FireGecko 1.7.3 on
// iOS 12.5.8). Linked into each binary built for iOS 13, this local copy is
// used instead of libSystem's. It returns at once, touching no register: the
// probe is a safety measure, not needed for the allocation itself, and iOS 12
// apps built for iOS 12 never had it.
	.text
	.globl ___chkstk_darwin
	.private_extern ___chkstk_darwin
	.p2align 2
___chkstk_darwin:
	ret
