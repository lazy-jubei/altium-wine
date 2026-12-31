#!/usr/bin/env python3
"""Source-scope check, not an interactive or visual test."""
from pathlib import Path
import unittest
PATCH = Path(__file__).resolve().parents[1] / "patches/0071-winemac-ad26-schematic-dirty-tiles.patch"
ADDED = "\n".join(line[1:] for line in PATCH.read_text().splitlines() if line.startswith("+") and not line.startswith("+++"))
class ScopeTests(unittest.TestCase):
    def test_exact_x2_and_native_gesture(self):
        for token in ('getenv("AD26_GDI_TILE")', 'u"X2.exe"', 'u"SchView"', 'u"TSCHView_GraphicalForm"', 'u"TDocumentForm"', 'NtUserChildWindowFromPointEx', 'NtUserGetDpiForWindow(current) != dpi', 'ad26_tile_gesture_allowed'):
            self.assertIn(token, ADDED)
        for forbidden in ('CM_GDI_TILE', 'CircuitMaker.exe', 'u"DXP.EXE"', 'ALTIUM_PAN_PROBE', 'ALTIUM_CM_SCHEMATIC_TIMING', 'fprintf(', 'send_mouse_input(', 'PostMessage(', 'SendMessage(', 'GetWindowText', 'window.title', 'license', 'entitlement'):
            self.assertNotIn(forbidden, ADDED)
    def test_backing_and_stock_mask(self):
        for token in ('kCGImageAlphaNoneSkipFirst', 'kCGBitmapByteOrder32Little', 'ad26_shape_exact_rectangle', 'ad26_tile_geometry_init', 'CGDataProviderRetain(provider)', 'retiredClients.count', 'ad26TileHost.superlayer', 'ad26TileRestoreRetried', 'if (tile_result == 2) return;', '[self ad26DropTiles]', 'macdrv_ad26_gdi_tile_has_backing(finished)', 'CGImageCreateWithImageInRect(maskedImage, imageRect)'):
            self.assertIn(token, ADDED)
        self.assertNotIn('kCAGravityCenter', ADDED) # do not change the ordinary AD full mask/crop behavior
if __name__ == "__main__": unittest.main()
