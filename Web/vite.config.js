import { defineConfig } from 'vite';
import react from '@vitejs/plugin-react';

// base: './' → GitHub Pages처럼 하위 주소(/virdie-share/)에 올려도 파일 경로가 깨지지 않음
export default defineConfig({
  plugins: [react()],
  base: './',
  build: {
    // Firebase를 별도 파일로 분리 → 화면 코드만 바뀌었을 때 사용자는 작은 파일만 다시 받음
    rollupOptions: { output: { manualChunks: { firebase: ['firebase/app', 'firebase/firestore'] } } },
    chunkSizeWarningLimit: 600,
  },
});
