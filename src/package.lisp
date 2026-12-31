(in-package #:cl-user)

;;; Everything raclette exports. raclette is the drawing library, after
;;; raylib; raclette.ui the user interface, after Dear ImGui; raclette.layout
;;; the layout engine, after Clay. The names are meant to be used with the
;;; nicknames rl, ui and lay, which a package takes for itself:
;;;
;;;   (defpackage #:my-app
;;;     (:use #:cl)
;;;     (:local-nicknames (#:rl #:raclette) (#:ui #:raclette.ui)
;;;                       (#:lay #:raclette.layout)))

(defpackage #:raclette
  (:use #:cl)
  (:local-nicknames (#:bt #:bordeaux-threads) (#:tg #:trivial-garbage))
  (:documentation "Windows, input, drawing, text, images and sound.")
  ;; The window and its loop
  (:export #:run #:start #:with-window #:close-window #:call-in-window #:request-frame #:frames-until
           #:retry-frame #:skip-frame
           #:window-width #:window-height #:window-density #:window-title #:window-focused-p
           #:fullscreen-p #:resize-window #:mouse-captured-p #:set-cursor #:clipboard
           #:expect-text #:expect-back #:share-file #:choose-file
           #:elapsed-time #:frame-time #:frame-count #:fps
           #:save-screenshot #:keep-picture
           #:no-sdl #:no-opengl)
  ;; Drawing without a window
  (:export #:with-image #:make-offscreen-window #:frame)
  ;; A loop of one's own
  (:export #:open-window #:window-events #:post-event #:begin-drawing #:with-drawing #:show-window #:window-image
           #:window-information
           #:sound-output #:open-sound-output #:sound-output-rate #:sound-output-device #:queue-samples
           #:queued-samples #:clear-samples #:close-sound-output)
  ;; Input
  (:export #:key-down-p #:key-pressed-p #:key-released-p #:typed-text
           #:mouse-x #:mouse-y #:mouse-dx #:mouse-dy #:mouse-wheel
           #:mouse-down-p #:mouse-pressed-p #:mouse-released-p #:double-clicked-p
           #:dropped-files #:events #:pointer-kind #:fingers
           #:gamepads #:gamepad-down-p #:gamepad-pressed-p #:gamepad-axis)
  ;; Colours
  (:export #:color #:rgba #:hsv #:color-hsv #:red #:green #:blue #:alpha #:fade #:mix
           #:+light-gray+ #:+gray+ #:+dark-gray+ #:+yellow+ #:+gold+ #:+orange+ #:+pink+ #:+red+
           #:+maroon+ #:+green+ #:+lime+ #:+dark-green+ #:+sky-blue+ #:+blue+ #:+dark-blue+
           #:+purple+ #:+violet+ #:+dark-purple+ #:+beige+ #:+brown+ #:+dark-brown+ #:+white+
           #:+black+ #:+blank+ #:+magenta+ #:+ray-white+)
  ;; Shapes
  (:export #:clear #:draw-pixel #:draw-line #:draw-lines #:draw-curve #:draw-rectangle
           #:draw-gradient #:draw-circle #:draw-ellipse #:draw-triangle #:draw-polygon
           #:path-begin #:path-to #:path-arc #:path-curve #:path-rectangle #:fill-path #:stroke-path)
  ;; How things are drawn
  (:export #:with-transform #:with-matrix #:with-clip #:with-blend
           #:canvas #:make-canvas #:with-canvas #:canvas-image
           #:shader #:make-shader #:shader-source #:with-shader #:shader-error)
  ;; Images
  (:export #:image #:make-image #:generate-image #:load-image #:save-image #:bad-image
           #:image-width #:image-height #:image-pixels #:image-filter #:pixel #:touch
           #:copy-image #:crop-image #:flip-image #:resize-image #:map-image #:blit
           #:draw-image)
  ;; Text
  (:export #:font #:load-font #:font-covers-p #:bad-font #:*font* #:*mono-font*
           #:draw-text #:measure-text #:text-width #:line-height #:wrap-text)
  ;; Space
  (:export #:vec3 #:vec3-x #:vec3-y #:vec3-z #:v+ #:v- #:v* #:v-dot #:v-cross #:v-length
           #:v-normalize #:v-lerp
           #:mat4 #:mat4-identity #:mat4* #:mat4-translate #:mat4-scale #:mat4-rotate
           #:mat4-orthographic #:mat4-perspective #:mat4-look-at #:mat4-invert #:transform-point
           #:camera #:make-camera #:camera-position #:camera-target #:camera-up #:camera-view
           #:orbit-camera #:with-camera-3d
           #:draw-line-3d #:draw-triangle-3d #:draw-grid #:draw-plane #:draw-cube #:draw-sphere
           #:draw-cylinder #:mesh #:make-mesh #:load-mesh #:draw-mesh
           #:space-to-screen #:screen-ray #:ray-hits-sphere #:ray-hits-cube)
  ;; Sound
  (:export #:sound #:make-sound #:make-sound-stream #:tone #:load-sound #:bad-sound #:sound-seconds
           #:play-sound #:stop-sound #:playing-p #:*volume* #:*sound-ahead*
           #:voice #:voice-volume #:voice-pan #:voice-pitch #:voice-loop #:voice-paused)
  ;; Arithmetic and overlap
  (:export #:clamp #:lerp #:remap #:radians
           #:point-in-rectangle-p #:point-in-circle-p #:point-in-triangle-p
           #:rectangles-overlap-p #:rectangle-intersection #:circles-overlap-p
           #:circle-overlaps-rectangle-p #:segment-intersection)
  ;; What raclette.ui and raclette.layout use besides, and import by name.
  (:intern #:f32 #:*draw-list* #:make-draw-list #:reset-draw-list #:append-draw-list
           #:current-clip #:vertex-count #:move-vertices #:reserve-rectangle #:set-rectangle
           #:keep-by-window #:glide #:+wheel-step+ #:parse-number #:keys-pressed
           #:finger-pan #:finger-held #:keyboard-hidden-p))

(defpackage #:raclette.ui
  (:use #:cl)
  (:local-nicknames (#:rl #:raclette) (#:tg #:trivial-garbage))
  (:import-from #:raclette #:f32 #:*draw-list* #:make-draw-list #:reset-draw-list #:append-draw-list
                #:current-clip #:vertex-count #:move-vertices #:reserve-rectangle #:set-rectangle
                #:keep-by-window #:glide #:+wheel-step+ #:parse-number #:keys-pressed
                #:finger-pan #:finger-held #:keyboard-hidden-p)
  (:documentation "Windows with widgets in them, in immediate mode: after Dear ImGui.")
  (:export #:with-ui #:reset-ui #:wants-mouse-p #:wants-keyboard-p)
  ;; Style
  (:export #:*style* #:*dark-style* #:*light-style* #:*touch-sizes* #:with-style #:style #:ink)
  ;; Windows and other panes
  (:export #:window #:child #:popup #:open-popup #:close-popup #:popup-open-p #:context-menu #:modal
           #:tooltip #:hint #:focus-window)
  ;; The dock
  (:export #:dock-space #:dock-layout #:save-layout #:load-layout)
  ;; Where things go
  (:export #:same-line #:spacing #:gap #:separator #:indent #:group #:with-width #:available-width
           #:available-height #:text-height #:field-height #:scroll-to #:scroll-to-here #:do-visible)
  ;; Text
  (:export #:text #:dim-text #:colored-text #:wrapped-text #:bullet-text #:heading #:value-text)
  ;; Buttons and choices
  (:export #:button #:small-button #:arrow-button #:invisible-button #:image #:image-button #:link
           #:checkbox #:radio-button #:selectable #:combo #:list-box)
  ;; Numbers, text and colours
  (:export #:slider #:drag #:number-field #:progress-bar #:text-field #:text-area
           #:color-field #:color-picker)
  ;; Trees, tabs and tables
  (:export #:tree-node #:section #:tabs #:tab
           #:table #:row #:cell #:sort-rows #:do-visible-rows)
  ;; Drag and drop
  (:export #:drag-source #:drop-target)
  ;; Selecting many
  (:export #:multi-select #:select-item)
  ;; Menus
  (:export #:main-menu-bar #:menu-bar #:menu #:menu-item #:menu-toggle #:shortcut-p)
  ;; Plots and objects
  (:export #:plot #:plot-lines #:plot-bars #:inspect-object #:object-parts)
  ;; Identity, state, and the last widget
  (:export #:with-id #:with-disabled #:remembered #:make-id
           #:item-hovered-p #:item-clicked-p #:item-active-p #:item-entered-p #:item-rectangle)
  ;; Everything at once
  (:export #:demo))

(defpackage #:raclette.layout
  (:use #:cl)
  (:local-nicknames (#:rl #:raclette))
  (:import-from #:raclette #:f32 #:current-clip #:keep-by-window #:glide #:+wheel-step+ #:finger-pan)
  (:documentation "Boxes that find their own sizes and places: after Clay.")
  (:export #:with-layout #:box #:text #:hovered-p #:clicked-p #:box-rectangle #:scroll-position))
