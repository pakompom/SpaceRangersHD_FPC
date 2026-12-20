// The game uses wrapping arithmetic and variable-sized buffers.
{$R-}
{$Q-}

// Boolean guards short-circuit unless a local B+ directive requests otherwise.
{$B-}

// Preserve Delphi's maximum field alignment across target CPUs.
{$A8}

// Preserve Delphi arithmetic boundaries and evaluation order.
{$LEGACYPC24 ON}
// Share PC24 rounding helpers to avoid duplicating the correction code.
{$PC24COMPACT ON}
{$DELPHIORDER ON}
{$DELPHIINTEGER32 ON}

{$I mods/NativeMods.inc}
