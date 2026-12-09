export interface NotificationRoute {
  hostId: string;
  worktreeId: string;
  paneKey: string;
  botId?: string;
  replyText?: string;
}

class NotificationRouteStore {
  private pending: NotificationRoute | null = null;
  listener: ((route: NotificationRoute) => void) | null = null;

  publish(route: NotificationRoute): void {
    if (this.listener) {
      this.pending = null;
      this.listener(route);
    } else {
      this.pending = route;
    }
  }

  consume(): NotificationRoute | null {
    const route = this.pending;
    this.pending = null;
    return route;
  }
}

export const notificationRoutes = new NotificationRouteStore();
