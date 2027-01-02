import { useContext, useState, useEffect } from 'react';
import { useIfStillMounted } from '@18f/identity-react-hooks';
import FileBase64CacheContext from '../context/file-base64-cache';

interface FileImageProps {
  /**
   * Image file.
   */
  file: Blob;

  /**
   * Image alt text.
   */
  alt: string;

  /**
   * Optional class name.
   */
  className?: string;
}

function FileImage({ file, alt, className }: FileImageProps) {
  const cache = useContext(FileBase64CacheContext);
  const [, forceRender] = useState<number | undefined>(undefined);
  const imageData = cache.get(file);
  const ifStillMounted = useIfStillMounted();

  useEffect(() => {
    const reader = new window.FileReader();
    reader.onload = ({ target }) => {
      cache.set(file, target?.result as string);
      ifStillMounted(forceRender)((prevState = 0) => 1 - prevState);
    };
    reader.readAsDataURL(file);
  }, [file]);

  const classes = [
    'document-capture-file-image',
    !imageData && 'document-capture-file-image--loading',
    className,
  ]
    .filter(Boolean)
    .join(' ');

  return imageData ? (
    <img src={imageData} alt={alt} className={classes} />
  ) : (
    <span className={classes} />
  );
}

export default FileImage;
