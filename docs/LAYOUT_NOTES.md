# Layout Notes

Parts of the browser are built with frame + autoresizing-mask layouts rather than
Auto Layout. This is deliberate, and it explains a symptom you may have hit.

## Symptom: controls pile up in the top-left corner

Some older browser views used to have Interface Builder's **Use Auto Layout**
enabled while defining **no Auto Layout constraints**, and set
`translatesAutoresizingMaskIntoConstraints = NO` on their subviews. That
combination is invalid: Auto Layout treats those views as having an ambiguous
position and size, and layout can resolve to `(0, 0)`.

Different presentation paths — `present` versus `push`, a different modal style,
a different presenting view controller — change **when** layout runs, so the same
screen could look correct in one path and broken in another.

## Current behaviour

Those internal views now use `useAutolayout="NO"` in the nib, so UIKit applies
classic struts and springs only, matching how they were originally laid out.

## What a host app may do

After updating the framework, any of these are supported:

```objc
[self presentViewController:browser animated:YES completion:nil];
[self.navigationController presentViewController:browser animated:YES completion:nil];
[self.navigationController pushViewController:browser animated:YES];
```

When pushing onto a `UINavigationController`, the browser's own Close button in
the nib is what you want to rely on, so hide the system back button:

```objc
browser.navigationItem.hidesBackButton = YES;
```

**Do not** toggle `[UILabel appearance].translatesAutoresizingMaskIntoConstraints`
or similar appearance proxies around this screen. Appearance proxies affect every
label in the process and can fight with the host's own Auto Layout.

## Rounded buttons and offscreen rendering

`layer.cornerRadius` alone does not cost an offscreen pass: Core Animation keeps
it on the fast path and rounds the layer background and border. It only turns
into a mask pass when combined with `masksToBounds` on a layer that has contents
(or with `layer.mask`, `shouldRasterize`, or a shadow that has no `shadowPath`),
so this project uses none of those.

That has one consequence worth knowing. A button's highlighted background image
is drawn as **contents**, and `cornerRadius` does not clip contents, so a plain
1x1 stretched pixel renders square corners inside a rounded border. The images
are therefore pre-rounded and stretched through cap insets
(`AGBKImageUtil roundedImageWithColor:cornerRadius:`, plus a small
`highlightedBackgroundImageForButton:color:` convenience that derives the radius
from the button's own layer): radius 5 and 8 buttons get a radius 3 and 6 image,
because the border is drawn inset and the fill has to stop at its inner edge.
No clipping is involved, so the corners stay correct at zero extra render cost.
