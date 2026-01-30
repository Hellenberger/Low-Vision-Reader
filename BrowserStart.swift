enum BrowserStart {
    case home(String)      // e.g. "https://www.google.com"
    case search(String)    // search query
    case navigate(String)  // absolute URL string
}
