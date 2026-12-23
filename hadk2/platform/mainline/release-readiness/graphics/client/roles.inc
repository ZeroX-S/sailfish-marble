/* Real Silica may create an additional transient for the Cover.
 * Do not treat a Cover as the focused fullscreen window. */
static unsigned transients,fullscreen_count;
static void transient(struct wl_client *c,struct wl_resource *shell,
                      struct wl_resource *parent,int32_t x,int32_t y,uint32_t flags) {
    (void)c;(void)x;(void)y;(void)flags;
    CHECK(parent && wl_resource_get_user_data(shell)!=parent);
    ++transients;
    puts("role=transient");
}
static void move_request(struct wl_client *c,struct wl_resource *shell,
                         struct wl_resource *seat,uint32_t serial) {
    (void)c;(void)shell;(void)seat;(void)serial;
}
static void resize_request(struct wl_client *c,struct wl_resource *shell,
                           struct wl_resource *seat,uint32_t serial,uint32_t edges) {
    (void)edges;move_request(c,shell,seat,serial);
}
static void popup_request(struct wl_client *c,struct wl_resource *shell,
                          struct wl_resource *seat,uint32_t serial,struct wl_resource *parent,
                          int32_t x,int32_t y,uint32_t flags) {
    (void)seat;(void)serial;transient(c,shell,parent,x,y,flags);
}
