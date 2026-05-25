import { useEffect, useMemo, useState } from 'react';

/**
 * LandingPage - Componente que carrega a página de landing via iframe
 */
export default function LandingPage() {
  const [landingHtml, setLandingHtml] = useState('');
  const [hasError, setHasError] = useState(false);

  useEffect(() => {
    // Scroll to top quando a página carrega
    window.scrollTo(0, 0);
  }, []);

  useEffect(() => {
    let isMounted = true;

    const loadLanding = async () => {
      try {
        setHasError(false);
        const response = await fetch(`/landing.html?v=${Date.now()}`, {
          cache: 'no-store',
        });

        if (!response.ok) {
          throw new Error('Não foi possível carregar a landing.');
        }

        const html = await response.text();
        if (!isMounted) return;
        setLandingHtml(html);
      } catch (error) {
        console.error('Erro ao carregar landing.html:', error);
        if (isMounted) {
          setHasError(true);
        }
      }
    };

    loadLanding();

    return () => {
      isMounted = false;
    };
  }, []);

  const iframeContent = useMemo(() => {
    if (!landingHtml) return '';
    if (landingHtml.includes('<base ')) return landingHtml;
    return landingHtml.replace('<head>', '<head><base href="/" />');
  }, [landingHtml]);

  if (hasError) {
    return (
      <div className="min-h-screen bg-white flex items-center justify-center p-6">
        <div className="text-center space-y-4 max-w-md">
          <h1 className="text-2xl font-bold text-slate-900">Erro ao abrir a landing</h1>
          <p className="text-slate-600">Nao foi possivel carregar a pagina inicial no momento.</p>
          <button
            onClick={() => window.location.reload()}
            className="inline-flex items-center justify-center rounded-md bg-slate-900 px-4 py-2 text-sm font-medium text-white hover:bg-slate-800"
          >
            Tentar novamente
          </button>
        </div>
      </div>
    );
  }

  return (
    <div className="w-full h-screen bg-white">
      {iframeContent ? (
        <iframe
          srcDoc={iframeContent}
          className="w-full h-full border-0"
          title="DuoVet - Página de Landing"
          referrerPolicy="no-referrer"
          sandbox="allow-same-origin allow-scripts allow-popups allow-forms"
        />
      ) : (
        <div className="w-full h-full flex items-center justify-center">
          <div className="w-10 h-10 border-4 border-slate-200 border-t-slate-800 rounded-full animate-spin" />
        </div>
      )}
    </div>
  );
}
