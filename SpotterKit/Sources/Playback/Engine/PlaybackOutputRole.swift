/// Which shared-output role an engine loads as. Role is a load identity: changing it means a fresh load.
public enum PlaybackOutputRole: Sendable {
    case primary
    case secondary
}
