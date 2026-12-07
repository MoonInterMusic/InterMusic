import { Component } from 'react';

// Last-resort guard: an unexpected error shows a message with a reload button instead of a black window.
export default class ErrorBoundary extends Component {
  constructor(props) {
    super(props);
    this.state = { error: null };
  }

  static getDerivedStateFromError(error) {
    return { error };
  }

  componentDidCatch(error, info) {
    console.error('InterMusic a rencontré une erreur', error, info?.componentStack);
  }

  render() {
    const { error } = this.state;
    if (!error) return this.props.children;
    return (
      <div className="crash">
        <div className="crash-box">
          <span className="crash-dot" />
          <h1 className="crash-title">Quelque chose s'est mal passé</h1>
          <p className="crash-sub">InterMusic a rencontré une erreur inattendue. Ta liste et tes réglages ne sont pas touchés.</p>
          <div className="crash-actions">
            <button type="button" className="btn primary" onClick={() => window.location.reload()}>Recharger</button>
          </div>
          <details className="crash-details">
            <summary>Détails techniques</summary>
            <pre>{String(error?.stack || error?.message || error)}</pre>
          </details>
        </div>
      </div>
    );
  }
}
