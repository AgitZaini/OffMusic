# Ikon OffMusic

**Note-3D** dipakai di macOS, Simulator iOS, dan target iPhone. Bentuk not dan baki mengacu pada musik yang tersimpan di perangkat. Ikon sebelumnya tetap ada di `Assets/AppIcon`.

| Konsep | 3D | Flat |
| --- | --- | --- |
| Not dan baki | [![Note 3D](Note-3D/ios/AppIcon60x60@2x.png)](Note-3D/icon-1024.png) | [![Note Flat](Note-Flat/ios/AppIcon60x60@2x.png)](Note-Flat/icon-1024.png) |
| Sampul piringan | [![Sleeve 3D](Sleeve-3D/ios/AppIcon60x60@2x.png)](Sleeve-3D/icon-1024.png) | [![Sleeve Flat](Sleeve-Flat/ios/AppIcon60x60@2x.png)](Sleeve-Flat/icon-1024.png) |
| Huruf O dan gelombang audio | [![Wave 3D](Wave-3D/ios/AppIcon60x60@2x.png)](Wave-3D/icon-1024.png) | [![Wave Flat](Wave-Flat/ios/AppIcon60x60@2x.png)](Wave-Flat/icon-1024.png) |

## Ekspor

Jalankan `swift Scripts/make-icons.swift` dari akar proyek untuk memperbarui keenam set. Setiap folder memuat PNG 1024 × 1024, sepuluh PNG iOS di `ios/`, dan `OffMusic.icns` untuk Dock dan Finder. Swift menggambar versi flat pada setiap ukuran. Untuk versi 3D, simpan `icon-1024.png` sebagai sumber.

Bundel Mac mengambil berkas ICNS lewat `Scripts/bundle-app.sh`. Simulator dan iPhone mengambil PNG dari folder yang sama lewat `iOSApp/Scripts/run-simulator.sh` dan grup AppIcon di `iOSApp/Device/OffMusicDevice.xcodeproj`.

## Sumber desain

Ketiga desain 3D dibuat dengan ImageGen bawaan menggunakan versi flat masing-masing sebagai acuan.

<details>
<summary>Prompt Note</summary>

Use case: style-transfer. Image 1 is the exact OffMusic app icon artwork to restyle. Produce one square 1024 x 1024 full-bleed production icon texture. Keep the exact silhouette, proportions, position, orientation, and negative spaces of the source design, including the little white spindle at the center of the purple record label. Change only the material and lighting to a refined dimensional 3D sculpted app icon seen STRAIGHT ON, orthographic. Form the white musical note out of thick pearl white ceramic with broad softly rounded bevels and soft lavender bounce light. Its round notehead resembles a white vinyl record with very delicate concentric pressed grooves around the purple center label, visually seamlessly fused to the stem. Form the U shaped download tray from glossy frosted light lilac glass with a luminous opaque interior and softly refractive highlights. The two raised shapes sit just above the same rich purple background, with carefully crafted soft purple contact shadows that fall to the lower right. Studio key light upper left, tactile, exquisite material contrast, clean legible, playful but minimal. The purple background is a smooth saturated violet gradient, brighter in the top left, deeper royal purple bottom right, full bleed from edge to edge including all four corners. No outer tile, no rounded square or border, no surrounding padding or frame, no edge bevel on background. No perspective tilt, no extraneous objects, no text, no watermark.

</details>

<details>
<summary>Prompt Sleeve</summary>

Use case: style-transfer. Image 1 is the exact flat design of a music app icon. Transform this design into a delightful high end 3D rendered icon, preserving the precise layout, spacing, silhouette, tilt, cutout shape and colors of the reference. Square full bleed 1024x1024. Straight-on, orthographic. One miniature graphite black vinyl record with fine concentric grooves and a sunny tangerine paper center label peeks out of a thick royal violet purple record pocket with a curved dip cutout. Replace the flat black record's graphic wedge with natural radiant fan-shaped pearlescent lilac reflections on rich dark physical vinyl grooves glinting under soft studio light. The sleeve is smooth satin violet silicone with gently rounded edges, slight dimensional thickness, and one plump, raised luminous pearl white play triangle with rounded corners molded onto its center exactly as the reference. Stunning tactile details, friendly minimalist design, sculpted volume. A little soft purple contact shadow falls down and right onto a solid pale lavender background. The lavender backdrop MUST occupy the entire square, all corners full bleed. No outer app tile, no rounded icon container, no white frame, no border, no extra elements, no text, no lettering.

</details>

<details>
<summary>Prompt Wave</summary>

Use case: style-transfer. Image 1 is the exact OffMusic logo to restyle in 3D. Keep the exact composition and silhouette: two opposing thick lavender arcs with round ends like a broken O with equal gaps top and bottom, and three mint green vertical pills in the middle (short left, tall center, medium right). Transform only material and light. Give the sculpted lavender arcs a gorgeous thick glossy iridescent glass with luminous lilac interior and a hint of violet and electric blue refracted edges, clean softboxes reflected along the curves. The three mint green pills are made of frosted satin turquoise glass emitting a subtle internal light. Raised rounded sculpted cross section, tactile, premium industrial design, very clear and bold even at small size. Straight-on orthographic, perfect geometry, no tilt. Deep midnight ink purple studio backdrop with restrained soft contact shadows and faint reflected light underneath the glass. Square, full bleed 1024x1024 image. Background fills every corner. No tile, no frame or border, no rounded app icon container, no extraneous shapes or lens flares, no type.

</details>
