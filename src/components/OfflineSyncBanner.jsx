import React, { useState, useEffect, useCallback } from 'react';
import { useQueryClient } from '@tanstack/react-query';
import { useOfflineStatus } from '../lib/offline';
import { invalidateAppDataQueries } from '../lib/query-client';
import { Wifi, WifiOff, RefreshCw, AlertCircle } from 'lucide-react';
import { motion, AnimatePresence } from 'framer-motion';

export default function OfflineSyncBanner() {
  const { isOnline, pendingCount, isSyncing } = useOfflineStatus();
  const [showBanner, setShowBanner] = useState(false);
  const queryClient = useQueryClient();

  const refreshCoreData = useCallback(async () => {
    await invalidateAppDataQueries(queryClient);
  }, [queryClient]);

  useEffect(() => {
    if (!isOnline) {
      setShowBanner(true);
      return undefined;
    }
    if (pendingCount > 0 || isSyncing) {
      setShowBanner(true);
      const timer = setTimeout(() => setShowBanner(false), 4500);
      return () => clearTimeout(timer);
    }
    const timer = setTimeout(() => setShowBanner(false), 2500);
    return () => clearTimeout(timer);
  }, [isOnline, pendingCount, isSyncing]);

  useEffect(() => {
    if (!isOnline) return;
    if (pendingCount !== 0) return;
    if (isSyncing) return;
    refreshCoreData();
  }, [isOnline, pendingCount, isSyncing, refreshCoreData]);

  return (
    <AnimatePresence>
      {showBanner && (
        <motion.div
          initial={{ y: -100, opacity: 0 }}
          animate={{ y: 0, opacity: 1 }}
          exit={{ y: -100, opacity: 0 }}
          className="fixed top-0 left-0 right-0 z-[100] p-2 flex justify-center pointer-events-none"
        >
          <div className={`
            pointer-events-auto
            flex items-center gap-3 px-4 py-2 rounded-full shadow-lg border
            ${isOnline 
              ? (pendingCount > 0 ? 'bg-amber-50 border-amber-200 text-amber-800' : 'bg-green-50 border-green-200 text-green-800')
              : 'bg-red-50 border-red-200 text-red-800'}
          `}>
            {!isOnline ? (
              <>
                <WifiOff className="w-4 h-4" />
                <span className="text-sm font-medium">Modo Offline</span>
              </>
            ) : pendingCount > 0 ? (
              <>
                {isSyncing ? (
                  <RefreshCw className="w-4 h-4 animate-spin" />
                ) : (
                  <AlertCircle className="w-4 h-4" />
                )}
                <span className="text-sm font-medium">
                  {isSyncing
                    ? 'Sincronizando alteracoes automaticamente...'
                    : `${pendingCount} alteracoes pendentes. A sincronizacao sera automatica quando houver conexao.`}
                </span>
              </>
            ) : (
              <>
                <Wifi className="w-4 h-4" />
                <span className="text-sm font-medium">Conectado e sincronizado</span>
              </>
            )}
          </div>
        </motion.div>
      )}
    </AnimatePresence>
  );
}
