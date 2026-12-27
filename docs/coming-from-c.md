# Coming from C

If you know raylib, Dear ImGui or Clay, this is what is called what here, and what is
different on purpose.

## raylib

| raylib | raclette |
|---|---|
| `InitWindow`, `while (!WindowShouldClose())`, `CloseWindow` | `(rl:run 'frame)` |
| `BeginDrawing`, `EndDrawing` | around `frame` already |
| `ClearBackground` | `clear` |
| `DrawRectangleRounded`, `DrawRectangleLinesEx`, `DrawRectanglePro` | `draw-rectangle` with `:radius`, `:outline`, `:rotation` |
| `DrawCircleSector`, `DrawRing` | `draw-circle` with `:start`, `:end`, `:outline` |
| `DrawSplineSegmentBezierCubic` | `draw-curve` |
| `DrawTexturePro` | `draw-image` with `:source`, `:width`, `:origin`, `:rotation` |
| `Image`, `Texture2D`, `LoadTextureFromImage`, `UpdateTexture` | `image` is both; `touch` after writing in its pixels |
| `UnloadTexture`, `UnloadFont`, `UnloadSound` ... | the garbage collector |
| `RenderTexture2D`, `BeginTextureMode` | `make-canvas`, `with-canvas` |
| `Camera2D`, `BeginMode2D` | `with-transform` |
| `Camera3D`, `BeginMode3D` | `make-camera`, `with-camera-3d` |
| `rlPushMatrix` ... | `with-matrix` |
| `BeginScissorMode`, `BeginBlendMode`, `BeginShaderMode` | `with-clip`, `with-blend`, `with-shader` |
| `IsKeyPressed(KEY_A)`, `IsKeyDown` | `(key-pressed-p :a)`, `key-down-p` |
| `GetMousePosition`, `GetMouseWheelMove` | `mouse-x`, `mouse-y`, `mouse-wheel` |
| `GetFrameTime`, `GetTime` | `frame-time`, `elapsed-time` |
| `GetScreenToWorldRay`, `GetRayCollisionBox` | `screen-ray`, `ray-hits-cube` |
| `CheckCollisionRecs`, `CheckCollisionCircleRec` ... | `rectangles-overlap-p`, `circle-overlaps-rectangle-p` ... |

What is not here: models with materials and animation, MP3, OGG and tracker music, image
formats other than PNG, more than one window, and mobile and web.

## Dear ImGui

| Dear ImGui | raclette |
|---|---|
| `NewFrame`, `Render` | `with-ui` |
| `Begin`, `End` | `window` |
| `BeginChild` | `child` |
| `SliderFloat("x", &x, 0, 1)`, `SliderInt` | `(slider "x" x 0 1)` |
| `DragFloat`, `InputFloat` | `drag`, `number-field` |
| `InputText`, `InputTextMultiline` | `text-field`, `text-area`; strings grow as they need |
| `"Label##id"`, `PushID`, `PopID` | `:id`, `with-id`, which take any object |
| `SameLine`, `Separator`, `BeginGroup`, `Indent` | `same-line`, `separator`, `group`, `indent` |
| `PushStyleColor`, `PushStyleVar`, `PopStyle...` | `with-style` |
| `PushItemWidth` | `with-width`, or `:width` |
| `TreeNodeEx`, `CollapsingHeader` | `tree-node`, `section` |
| `BeginTable`, `TableNextRow`, `TableNextColumn` | `table`, `row`, `cell` |
| `ImGuiListClipper` | `do-visible`, `do-visible-rows` |
| `DockSpaceOverViewport`, `DockBuilder...` | `dock-space`, whose layout is a list |
| `imgui.ini` | `save-layout`, `load-layout` |
| `BeginDragDropSource`, `BeginDragDropTarget` | `drag-source`, `drop-target` |
| `BeginMultiSelect` | `multi-select`, `select-item` |
| `PlotLines`, `PlotHistogram`, and ImPlot | `plot-lines`, `plot-bars`, `plot` |
| `IsItemHovered`, `GetItemRectMin` | `item-hovered-p`, `item-rectangle` |
| `InvisibleButton` and `ImDrawList` | `invisible-button` and `rl` |
| `io.WantCaptureMouse` | `wants-mouse-p` |
| `ShowDemoWindow` | `demo` |

There is no `End` to forget: what C begins and ends is a macro here. What is not here
yet: windows outside the main window.

## Clay

| Clay | raclette |
|---|---|
| `Clay_BeginLayout`, `Clay_EndLayout`, and a renderer | `with-layout`, which draws |
| `CLAY({ ... }) { ... }` | `(box (...) ...)` |
| `CLAY_SIZING_GROW(0)`, `FIT`, `FIXED`, `PERCENT(0.3)` | `:grow`, `:fit`, a number, `(:percent 30)` |
| `childAlignment`, `childGap` | `:align-x`, `:align-y`, `:gap` |
| `CLAY_TEXT` | `text` |
| `Clay_Hovered` | `hovered-p`, `clicked-p` |
| `.clip`, `Clay_UpdateScrollContainers` | `:scroll` |
| `.floating` | `:float` |
| `.custom` | `:draw` |
| the arena and its size | nothing to give |
